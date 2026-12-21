-- <CR> in go output: open the file.go:line under the cursor.
local M = {}

--- Window to open a file in: the previous window if it holds a normal buffer,
--- else any normal window in the tab.
---@return integer|nil
local function edit_win()
    local prev = vim.fn.win_getid(vim.fn.winnr('#'))
    local function normal(w)
        return w ~= 0
            and vim.api.nvim_win_is_valid(w)
            and vim.bo[vim.api.nvim_win_get_buf(w)].buftype == ''
            and vim.api.nvim_win_get_config(w).relative == ''
    end
    if normal(prev) then
        return prev
    end
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if normal(w) then
            return w
        end
    end
    return nil
end

--- Open `path` at `lnum`/`col` in an editing window.
---@param path string
---@param lnum integer
---@param col? integer 1-based
function M.open_at(path, lnum, col)
    local win = edit_win()
    if win then
        vim.api.nvim_set_current_win(win)
    else
        vim.cmd('topleft split')
    end
    vim.cmd.edit(vim.fn.fnameescape(path))
    local buf = vim.api.nvim_get_current_buf()
    lnum = math.max(1, math.min(lnum, vim.api.nvim_buf_line_count(buf)))
    vim.api.nvim_win_set_cursor(0, { lnum, math.max(0, (col or 1) - 1) })
    vim.cmd('normal! zz')
end

--- Resolve a file name printed by go: absolute, relative to the module root,
--- relative to the package folder, or (bare test file name) found under root.
---@param file string
---@param root string
---@param dir? string
---@return string|nil
function M.resolve(file, root, dir)
    local candidates = {}
    if file:sub(1, 1) == '/' then
        candidates = { file }
    else
        file = file:gsub('^%./', '')
        if dir then
            candidates[#candidates + 1] = vim.fs.joinpath(dir, file)
        end
        candidates[#candidates + 1] = vim.fs.joinpath(root, file)
    end
    for _, c in ipairs(candidates) do
        if vim.uv.fs_stat(c) then
            return vim.fs.normalize(c)
        end
    end
    if not file:find('/') then
        local found = vim.fs.find(file, { path = root, type = 'file', limit = 1 })
        return found[1]
    end
    return nil
end

--- Open the first file.go:line on the current line.
---@param root string
---@param dir? string
function M.from_line(root, dir)
    local line = vim.api.nvim_get_current_line()
    for file, lnum, col in line:gmatch('([%w_%.%-/]*[%w_]%.go):(%d+):?(%d*)') do
        local path = M.resolve(file, root, dir)
        if path then
            return M.open_at(path, tonumber(lnum), tonumber(col))
        end
    end
    vim.notify('go.nvim: no file:line on this line', vim.log.levels.INFO)
end

return M
