-- Turn go build / vet / test output into quickfix items.
local M = {}

local function strip_ansi(s)
    return (s:gsub('\27%[[%d;?]*[%a]', ''):gsub('\r', ''))
end

local function join(dir, file)
    if file:sub(1, 1) == '/' then
        return vim.fs.normalize(file)
    end
    return vim.fs.normalize(vim.fs.joinpath(dir, (file:gsub('^%./', ''))))
end

--- `module` path from <root>/go.mod.
---@param root string
---@return string|nil
function M.module_path(root)
    local ok, lines = pcall(vim.fn.readfile, vim.fs.joinpath(root, 'go.mod'), '', 20)
    if not ok then
        return nil
    end
    for _, l in ipairs(lines) do
        local m = l:match('^%s*module%s+(%S+)')
        if m then
            return (m:gsub('^"(.*)"$', '%1'))
        end
    end
    return nil
end

--- Folder of an import path inside the module, if it belongs to it.
---@param import string
---@param root string
---@param module? string
---@return string|nil
local function import_dir(import, root, module)
    if not module then
        return nil
    end
    if import == module then
        return root
    end
    if vim.startswith(import, module .. '/') then
        return vim.fs.joinpath(root, import:sub(#module + 2))
    end
    return nil
end

---@class GolangQfOpts
---@field root string module root (cwd of the go command)
---@field dir? string package folder used for test file names not otherwise resolved
---@field module? string module path (read from go.mod when omitted)

--- Parse go output into quickfix items.
---@param lines string[]
---@param opts GolangQfOpts
---@return table[] items for setqflist
function M.parse(lines, opts)
    local root = opts.root
    local module = opts.module or M.module_path(root)
    local items, pending = {}, {}
    local seen = {}

    local function add(item)
        local key = ('%s:%d:%s'):format(item.filename, item.lnum, item.text)
        if not seen[key] then
            seen[key] = true
            items[#items + 1] = item
        end
    end

    local function flush(dir)
        for _, p in ipairs(pending) do
            p.filename = join(dir, p.filename)
            add(p)
        end
        pending = {}
    end

    for _, raw in ipairs(lines) do
        local line = strip_ansi(raw)
        -- Package summary closes the test output of one package.
        local import = line:match('^FAIL%s+(%S+)%s') or line:match('^ok%s+(%S+)%s')
        if import then
            flush(import_dir(import, root, module) or opts.dir or root)
        else
            -- Panic / stack frame: \t/abs/path/file.go:42 +0x1d (only files in the module).
            local abs, slnum = line:match('^%s+(/[^%s:]+%.go):(%d+)')
            if abs then
                if vim.startswith(abs, root .. '/') then
                    add({
                        filename = abs,
                        lnum = tonumber(slnum),
                        col = 0,
                        text = 'panic',
                        type = 'E',
                    })
                end
            else
                local indent, file, lnum, col, text =
                    line:match('^(%s*)([^%s:]+%.go):(%d+):(%d+):%s*(.*)$')
                if not file then
                    indent, file, lnum, text = line:match('^(%s*)([^%s:]+%.go):(%d+):%s*(.*)$')
                end
                if file then
                    local item = {
                        filename = file,
                        lnum = tonumber(lnum),
                        col = tonumber(col) or 0,
                        text = text,
                        type = 'E',
                    }
                    if indent ~= '' and not file:find('/') then
                        -- t.Errorf location: a bare file name in the package under test.
                        pending[#pending + 1] = item
                    else
                        item.filename = join(root, file)
                        add(item)
                    end
                end
            end
        end
    end
    flush(opts.dir or root)
    return items
end

--- Fill the quickfix list from go output; clear it when there is nothing.
---@param lines string[]
---@param opts GolangQfOpts
---@param title string
---@return integer count
function M.load(lines, opts, title)
    local items = M.parse(lines, opts)
    vim.fn.setqflist({}, ' ', { title = title, items = items })
    if #items > 0 and require('golang.config').options.quickfix.open then
        local win = vim.api.nvim_get_current_win()
        vim.cmd('botright copen')
        vim.api.nvim_set_current_win(win)
    end
    return #items
end

return M
