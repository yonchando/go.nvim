local M = {}

local function api()
    local ok, a = pcall(require, 'nvim-tree.api')
    return ok and a or nil
end

--- Absolute path of the nvim-tree node under the cursor (file or folder).
---@return string|nil
function M.node_path()
    local a = api()
    if not a then
        return nil
    end
    local node = a.tree.get_node_under_cursor()
    return node and node.absolute_path or nil
end

return M
