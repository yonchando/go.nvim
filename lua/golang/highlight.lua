-- Colors for go test / build output. go test prints no colors, so buffers
-- flagged with vim.b.golang_output get them from a decoration provider
-- (ephemeral extmarks on visible lines only; terminal text is untouched).
local M = {}

local ns = vim.api.nvim_create_namespace('golang_highlight')

M.groups = {
    GolangPass = 'DiagnosticOk',
    GolangFail = 'DiagnosticError',
    GolangSkip = 'DiagnosticWarn',
    GolangRun = 'Comment',
    GolangTestName = '@function',
    GolangPath = '@string.special.path',
    GolangLineNr = '@number',
    GolangDuration = 'Comment',
    GolangCoverage = '@number',
    GolangPackage = '@module',
}

local function define()
    for group, link in pairs(M.groups) do
        vim.api.nvim_set_hl(0, group, { link = link, default = true })
    end
    -- Paths look clickable (<CR> jumps to them).
    vim.api.nvim_set_hl(0, 'GolangPathUnderline', { underline = true, default = true })
end

---@alias GolangHlMatch { [1]: integer, [2]: integer, [3]: string } 0-based start, end (exclusive), group

--- Highlight ranges of one output line.
---@param line string
---@return GolangHlMatch[]
function M.matches(line)
    local out = {}
    local function add(s, e, group)
        if s and e and e > s then
            out[#out + 1] = { s, e, group }
        end
    end
    -- string.find positions (1-based, inclusive) → 0-based, exclusive
    local function span(s, e, group)
        if s then
            add(s - 1, e, group)
        end
    end
    local function capture(pat, group, init)
        local s, e = line:find(pat, init)
        span(s, e, group)
        return s, e
    end

    local verdict = {
        PASS = 'GolangPass',
        FAIL = 'GolangFail',
        SKIP = 'GolangSkip',
    }

    -- --- PASS: TestX/sub (0.00s)
    local m_s, word, m_e = line:match('^%s*()%-%-%- (%u+):()')
    if m_s and verdict[word] then
        add(m_s - 1, m_e - 1, verdict[word])
        local n_s, n_e = line:find('%S+', m_e)
        span(n_s, n_e, 'GolangTestName')
        capture('%(%d+%.?%d*s%)', 'GolangDuration', m_e)
        return out
    end

    -- === RUN TestX/sub
    local r_s, r_e = line:find('^=== %u+')
    if r_s then
        span(r_s, r_e, 'GolangRun')
        local n_s, n_e = line:find('%S+', r_e + 1)
        span(n_s, n_e, 'GolangTestName')
        return out
    end

    -- PASS / FAIL alone
    if line:match('^PASS%s*$') then
        return { { 0, 4, 'GolangPass' } }
    end
    if line:match('^FAIL%s*$') then
        return { { 0, 4, 'GolangFail' } }
    end

    -- ok  example.com/pkg  0.01s  coverage: 80.0% of statements
    -- FAIL example.com/pkg  0.01s
    local head = line:match('^(ok)%s') or line:match('^(FAIL)%s')
    if head then
        add(0, #head, head == 'ok' and 'GolangPass' or 'GolangFail')
        local p_s, p_e = line:find('%S+', #head + 1)
        span(p_s, p_e, 'GolangPackage')
        if p_e then
            capture('%d+%.?%d*s', 'GolangDuration', p_e + 1)
            capture('%(cached%)', 'GolangDuration', p_e + 1)
            capture('coverage: [%d%.]+%%', 'GolangCoverage', p_e + 1)
            capture('%[build failed%]', 'GolangFail', p_e + 1)
            capture('%[setup failed%]', 'GolangFail', p_e + 1)
        end
        return out
    end

    -- ?    example.com/pkg  [no test files]
    if line:match('^%?%s') then
        local p_s, p_e = line:find('%S+', 2)
        span(p_s, p_e, 'GolangPackage')
        capture('%[no test files%]', 'GolangSkip')
        return out
    end

    -- # example.com/pkg (build error header)
    local h_s, h_e = line:find('^# %S+')
    if h_s then
        span(h_s + 2, h_e, 'GolangPackage')
        return out
    end

    local pn_s, pn_e = line:find('^panic:')
    span(pn_s, pn_e, 'GolangFail')

    -- file.go:12:3 anywhere on the line
    local init = 1
    while true do
        local s, file_e, lnum_e = line:match('()[%w_%.%-/]*[%w_]%.go():%d+()', init)
        if not s then
            break
        end
        local c_e = line:match('^:%d+()', lnum_e)
        add(s - 1, file_e - 1, 'GolangPath')
        add(s - 1, file_e - 1, 'GolangPathUnderline')
        add(file_e - 1, (c_e or lnum_e) - 1, 'GolangLineNr')
        init = c_e or lnum_e
    end
    return out
end

local function on_win(_, _, bufnr)
    return vim.b[bufnr].golang_output == true and require('golang.config').options.highlight
end

local function on_line(_, _, bufnr, row)
    local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1]
    if not line or line == '' then
        return
    end
    for _, m in ipairs(M.matches(line)) do
        pcall(vim.api.nvim_buf_set_extmark, bufnr, ns, row, m[1], {
            end_col = math.min(m[2], #line),
            hl_group = m[3],
            ephemeral = true,
            priority = m[3] == 'GolangPathUnderline' and 101 or 100,
        })
    end
end

local did_setup = false

function M.setup()
    define()
    if did_setup then
        return
    end
    did_setup = true
    vim.api.nvim_create_autocmd('ColorScheme', {
        group = vim.api.nvim_create_augroup('golang_highlight', { clear = true }),
        callback = define,
    })
    vim.api.nvim_set_decoration_provider(ns, { on_win = on_win, on_line = on_line })
end

--- Mark a buffer as go output so it gets colored.
---@param bufnr integer
function M.attach(bufnr)
    M.setup()
    vim.b[bufnr].golang_output = true
end

return M
