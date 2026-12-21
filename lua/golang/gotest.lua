-- Pure parsing of Go test files: test funcs, t.Run subtests, -run patterns.
-- Works on a list of lines (unsaved buffers too) with a tiny lexer that skips
-- strings, runes and comments while counting braces.
local M = {}

---@class GolangTestNode
---@field kind "test"|"benchmark"|"example"|"fuzz"|"subtest"
---@field name string display name (subtest: as written; dynamic: the expression)
---@field full_name string go -run name, e.g. "TestX/sub_case"
---@field lnum integer 1-based start line
---@field end_lnum integer 1-based end line
---@field dynamic? boolean t.Run(tt.name, …): name only known at run time
---@field field? string struct field used for a dynamic name ("name" in tt.name)
---@field parent? GolangTestNode
---@field children GolangTestNode[]

local prefixes = {
    { 'Test', 'test' },
    { 'Benchmark', 'benchmark' },
    { 'Example', 'example' },
    { 'Fuzz', 'fuzz' },
}

--- Test function declared on `line`, if any.
---@param line string
---@return string|nil name, string|nil kind
function M.func_name(line)
    local name = line:match('^func%s+([%w_]+)%s*%(')
    if not name then
        return nil
    end
    for _, p in ipairs(prefixes) do
        local prefix, kind = p[1], p[2]
        if vim.startswith(name, prefix) then
            local rest = name:sub(#prefix + 1)
            -- go test only runs TestXxx where Xxx does not start with a lowercase letter.
            if rest == '' or not rest:sub(1, 1):match('%l') then
                return name, kind
            end
        end
    end
    return nil
end

--- go test rewrites subtest names: spaces become underscores.
---@param name string
---@return string
function M.sanitize(name)
    return (name:gsub('%s', '_'))
end

--- t.Run(…) on `line`: literal name, or a dynamic selector like tt.name.
---@param line string
---@return { name: string, dynamic?: boolean, field?: string }|nil
function M.run_call(line)
    local lit = line:match('%.Run%(%s*"([^"]*)"') or line:match('%.Run%(%s*`([^`]*)`')
    if lit then
        return { name = lit }
    end
    local expr = line:match('%.Run%(%s*([%w_%.]+)%s*,')
    if expr then
        return { name = expr, dynamic = true, field = expr:match('([%w_]+)$') }
    end
    return nil
end

--- Brace delta of a line, skipping strings, runes and comments.
--- `st` carries block-comment / raw-string state across lines.
---@param line string
---@param st { block?: boolean, raw?: boolean }
---@param on_brace fun(delta: integer)
local function scan(line, st, on_brace)
    local i, n = 1, #line
    while i <= n do
        local c = line:sub(i, i)
        if st.block then
            local e = line:find('*/', i, true)
            if not e then
                return
            end
            st.block, i = false, e + 2
        elseif st.raw then
            local e = line:find('`', i, true)
            if not e then
                return
            end
            st.raw, i = false, e + 1
        elseif c == '/' and line:sub(i + 1, i + 1) == '/' then
            return
        elseif c == '/' and line:sub(i + 1, i + 1) == '*' then
            st.block, i = true, i + 2
        elseif c == '`' then
            st.raw, i = true, i + 1
        elseif c == '"' or c == "'" then
            local j = i + 1
            while j <= n do
                local d = line:sub(j, j)
                if d == '\\' then
                    j = j + 2
                elseif d == c then
                    break
                else
                    j = j + 1
                end
            end
            i = j + 1
        else
            if c == '{' then
                on_brace(1)
            elseif c == '}' then
                on_brace(-1)
            end
            i = i + 1
        end
    end
end

--- Parse test functions and their (nested) t.Run subtests.
---@param lines string[]
---@return GolangTestNode[]
function M.parse_lines(lines)
    local roots, stack = {}, {}
    local depth = 0
    local st = {}
    for i, line in ipairs(lines) do
        if not (st.block or st.raw) then
            if depth == 0 then
                local name, kind = M.func_name(line)
                if name then
                    local node = {
                        kind = kind,
                        name = name,
                        full_name = name,
                        lnum = i,
                        end_lnum = i,
                        children = {},
                    }
                    roots[#roots + 1] = node
                    stack[#stack + 1] = { node = node, start = 0, opened = false }
                end
            elseif #stack > 0 then
                local call = M.run_call(line)
                if call then
                    local parent = stack[#stack].node
                    local node = {
                        kind = 'subtest',
                        name = call.name,
                        full_name = call.dynamic and parent.full_name
                            or (parent.full_name .. '/' .. M.sanitize(call.name)),
                        lnum = i,
                        end_lnum = i,
                        dynamic = call.dynamic,
                        field = call.field,
                        parent = parent,
                        children = {},
                    }
                    parent.children[#parent.children + 1] = node
                    stack[#stack + 1] = { node = node, start = depth, opened = false }
                end
            end
        end
        scan(line, st, function(delta)
            depth = depth + delta
            local top = stack[#stack]
            if delta > 0 then
                if top and not top.opened and depth > top.start then
                    top.opened = true
                end
            else
                while top and top.opened and depth <= top.start do
                    top.node.end_lnum = i
                    table.remove(stack)
                    top = stack[#stack]
                end
            end
        end)
    end
    -- Unterminated (file being edited): close at EOF.
    for _, item in ipairs(stack) do
        item.node.end_lnum = #lines
    end
    return roots
end

---@param bufnr integer
---@return GolangTestNode[]
function M.parse_buf(bufnr)
    return M.parse_lines(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
end

---@param path string
---@return GolangTestNode[]
function M.parse_file(path)
    local buf = vim.fn.bufnr(path)
    if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
        return M.parse_buf(buf)
    end
    local ok, lines = pcall(vim.fn.readfile, path)
    return ok and M.parse_lines(lines) or {}
end

--- Deepest node whose range contains `lnum`.
---@param nodes GolangTestNode[]
---@param lnum integer
---@return GolangTestNode|nil
function M.node_at(nodes, lnum)
    for _, n in ipairs(nodes) do
        if n.lnum <= lnum and lnum <= n.end_lnum then
            return M.node_at(n.children, lnum) or n
        end
    end
    return nil
end

--- Braces of one line in order (+1 / -1), strings and comments skipped.
---@param line string
---@return integer[]
local function braces(line)
    local out = {}
    scan(line, {}, function(d)
        out[#out + 1] = d
    end)
    return out
end

--- Table-driven case name around `lnum`: the `field: "value"` of the struct
--- literal the cursor is in. Searches up to the literal's `{` and down to
--- its `}`, only at that nesting level.
---@param lines string[]
---@param lnum integer
---@param field string
---@return string|nil
function M.case_name(lines, lnum, field)
    local pat = '[{,%s]' .. vim.pesc(field) .. '%s*:%s*"([^"]*)"'
    local pat_raw = '[{,%s]' .. vim.pesc(field) .. '%s*:%s*`([^`]*)`'
    local function at(i)
        local l = ' ' .. (lines[i] or '')
        return l:match(pat) or l:match(pat_raw)
    end
    local function boundary(l)
        return l:match('^func%s') or l:match('^}')
    end

    local here = lines[lnum] or ''
    if boundary(here) then
        return nil
    end
    local found = at(lnum)
    if found then
        return found
    end

    -- Where does the cursor line leave us? A line opening the literal ("{")
    -- puts the cursor inside it; a line closing more than it opens ends it.
    local depth = 0
    for _, d in ipairs(braces(here)) do
        depth = depth + d
    end
    local opens_here = depth > 0

    if not opens_here then
        depth = 0
        for i = lnum - 1, math.max(1, lnum - 100), -1 do
            if boundary(lines[i]) then
                break
            end
            local bs = braces(lines[i])
            local start = false
            for k = #bs, 1, -1 do
                depth = depth - bs[k]
                if depth < 0 then
                    start = true
                    break
                end
            end
            if depth <= 0 then
                found = at(i)
                if found then
                    return found
                end
            end
            if start then
                break
            end
        end
    end

    depth = 0
    for i = lnum + 1, math.min(#lines, lnum + 100) do
        if boundary(lines[i]) then
            break
        end
        local stop = false
        for _, d in ipairs(braces(lines[i])) do
            depth = depth + d
            if depth < 0 then
                stop = true
                break
            end
        end
        if stop then
            break
        end
        if depth == 0 then
            found = at(i)
            if found then
                return found
            end
        end
    end
    return nil
end

--- Escape a string for Go's RE2.
---@param s string
---@return string
function M.regex_escape(s)
    return (s:gsub('[%\\%.%+%*%?%(%)%|%[%]%{%}%^%$]', '\\%0'))
end

--- -run / -bench pattern for a full name: each /-part anchored, e.g. ^TestX$/^a_b$.
---@param full_name string
---@return string
function M.name_pattern(full_name)
    local parts = vim.split(full_name, '/', { plain = true })
    for i, p in ipairs(parts) do
        parts[i] = '^' .. M.regex_escape(p) .. '$'
    end
    return table.concat(parts, '/')
end

--- Top-level function of a node.
---@param node GolangTestNode
---@return GolangTestNode
function M.root_of(node)
    while node.parent do
        node = node.parent
    end
    return node
end

--- go test flags that select one test name.
---@param full_name string
---@param kind string kind of the top-level func
---@return string[]
function M.select_args(full_name, kind)
    if kind == 'benchmark' then
        return { '-run', '^$', '-bench', M.name_pattern(full_name) }
    end
    return { '-run', M.name_pattern(full_name) }
end

--- go test flags that run every top-level test of a file (tests, fuzz seeds,
--- examples; benchmarks only when the file has nothing else).
---@param nodes GolangTestNode[]
---@return string[]|nil
function M.file_args(nodes)
    local tests, benches = {}, {}
    for _, n in ipairs(nodes) do
        local list = n.kind == 'benchmark' and benches or tests
        list[#list + 1] = M.regex_escape(n.name)
    end
    if #tests > 0 then
        return { '-run', '^(' .. table.concat(tests, '|') .. ')$' }
    elseif #benches > 0 then
        return { '-run', '^$', '-bench', '^(' .. table.concat(benches, '|') .. ')$' }
    end
    return nil
end

--- Flat list of runnable nodes (dynamic subtests skipped), depth-first.
---@param nodes GolangTestNode[]
---@param out? GolangTestNode[]
---@return GolangTestNode[]
function M.flatten(nodes, out)
    out = out or {}
    for _, n in ipairs(nodes) do
        if not n.dynamic then
            out[#out + 1] = n
        end
        M.flatten(n.children, out)
    end
    return out
end

return M
