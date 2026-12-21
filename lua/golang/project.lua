local M = {}

--- Go module root (folder containing go.mod) above `path`.
---@param path? string file or directory to search upward from
---@return string|nil
function M.root(path)
    path = path or M.current_dir()
    return vim.fs.root(path, 'go.mod')
end

--- Folder that best represents "here": the nvim-tree node under the cursor,
--- the current file's folder, or the cwd.
---@return string
function M.current_dir()
    if vim.bo.filetype == 'NvimTree' then
        local path = require('golang.nvim_tree').node_path()
        if path then
            return vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
        end
    end
    local name = vim.api.nvim_buf_get_name(0)
    if vim.bo.buftype == '' and name ~= '' then
        return vim.fs.dirname(name)
    end
    return vim.uv.cwd()
end

--- Path of `path` relative to `root`; '.' for the root itself.
---@param path string
---@param root string
---@return string
function M.relative(path, root)
    path = vim.fs.normalize(path)
    root = vim.fs.normalize(root)
    if path == root then
        return '.'
    end
    local rel = vim.fs.relpath and vim.fs.relpath(root, path)
    if not rel then
        local prefix = root:gsub('/+$', '') .. '/'
        rel = vim.startswith(path, prefix) and path:sub(#prefix + 1) or path
    end
    return rel == '' and '.' or rel
end

--- go package argument for `dir` relative to `root`: "." or "./a/b".
---@param dir string
---@param root string
---@return string
function M.package_arg(dir, root)
    local rel = M.relative(dir, root)
    if rel == '.' then
        return '.'
    end
    return './' .. rel
end

--- Command prefix for go.
---@return string[]
function M.go_cmd()
    return { require('golang.config').options.go }
end

return M
