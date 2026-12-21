local M = {}

---@class GolangConfig
M.defaults = {
    -- go executable.
    go = 'go',
    -- Force one runner for every command: "job" | "terminal". nil = per-command default.
    runner = nil,
    -- "telescope" (falls back to vim.ui.select when telescope is missing) | "select"
    picker = 'telescope',
    terminal = {
        position = 'botright',
        size = 15,
    },
    output = {
        size = 10,
        -- Close the output split automatically after a successful job.
        auto_close = false,
    },
    quickfix = {
        -- Open the quickfix window when a run reported errors (the list is filled either way).
        open = false,
    },
    -- Color go test / build output (PASS green, FAIL red, paths, test names, …).
    highlight = true,
    -- Move the cursor into the output window when a command starts.
    focus = true,
    test = {
        -- Arguments added to every go test run.
        args = { '-v', '-count=1' },
        -- A directory path tests the folder and its subfolders (./dir/...).
        recursive_dirs = true,
    },
    lint = {
        cmd = { 'golangci-lint', 'run' },
    },
}

M.options = vim.deepcopy(M.defaults)

---@param opts? GolangConfig
function M.setup(opts)
    M.options = vim.tbl_deep_extend('force', vim.deepcopy(M.defaults), opts or {})
end

return M
