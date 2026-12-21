local M = {}

---@class GolangCliEntry
---@field name string label shown in the picker, and the key for require('golang').run_entry(name)
---@field args? string[] go arguments
---@field command? fun(): string[] full command instead of go args (e.g. golangci-lint)
---@field desc? string
---@field runner? "job"|"terminal"
---@field prompt? string ask for extra arguments with this prompt
---@field insert? boolean enter terminal insert mode (interactive programs)
---@field quickfix? boolean load quickfix from the output (default true)
---@field here? boolean run on the current package instead of the module root
---@field action? "custom"|"test_list"
---@field available? fun(): boolean hide the entry when false

---@type GolangCliEntry[]
M.cli = {
    {
        name = 'run',
        args = { 'run', '.' },
        desc = 'go run . (current package)',
        runner = 'terminal',
        insert = true,
        quickfix = false,
        here = true,
    },
    {
        name = 'run…',
        args = { 'run', '.' },
        desc = 'go run . with program arguments',
        runner = 'terminal',
        insert = true,
        quickfix = false,
        here = true,
        prompt = 'go run . ',
    },
    { name = 'build', args = { 'build', './...' }, desc = 'Build every package', runner = 'job' },
    { name = 'test', args = { 'test', './...' }, desc = 'Test every package', runner = 'terminal' },
    {
        name = 'test -race',
        args = { 'test', '-race', './...' },
        desc = 'Tests with the race detector',
        runner = 'terminal',
    },
    {
        name = 'test -cover',
        args = { 'test', '-cover', './...' },
        desc = 'Tests with coverage',
        runner = 'terminal',
    },
    { name = 'test list…', action = 'test_list', desc = 'Pick a test of the current file' },
    {
        name = 'vet',
        args = { 'vet', './...' },
        desc = 'Report suspicious constructs',
        runner = 'job',
    },
    { name = 'fmt', args = { 'fmt', './...' }, desc = 'gofmt every package', runner = 'job' },
    {
        name = 'mod tidy',
        args = { 'mod', 'tidy' },
        desc = 'Sync go.mod with imports',
        runner = 'job',
    },
    {
        name = 'mod download',
        args = { 'mod', 'download' },
        desc = 'Download modules',
        runner = 'job',
    },
    { name = 'mod vendor', args = { 'mod', 'vendor' }, desc = 'Make vendor/', runner = 'job' },
    {
        name = 'get',
        args = { 'get' },
        desc = 'Add / upgrade a dependency',
        prompt = 'go get ',
        runner = 'job',
    },
    { name = 'install', args = { 'install' }, desc = 'Install the main package', runner = 'job' },
    {
        name = 'generate',
        args = { 'generate', './...' },
        desc = 'Run //go:generate',
        runner = 'job',
    },
    {
        name = 'clean -testcache',
        args = { 'clean', '-testcache' },
        desc = 'Drop cached test results',
        runner = 'job',
    },
    {
        name = 'work sync',
        args = { 'work', 'sync' },
        desc = 'Sync go.work modules',
        runner = 'job',
        available = function()
            return vim.fs.root(vim.uv.cwd(), 'go.work') ~= nil
        end,
    },
    {
        name = 'lint',
        desc = 'golangci-lint run',
        runner = 'job',
        command = function()
            return vim.deepcopy(require('golang.config').options.lint.cmd)
        end,
        available = function()
            local cmd = require('golang.config').options.lint.cmd
            return vim.fn.executable(cmd[1]) == 1
        end,
    },
    { name = 'env', args = { 'env' }, desc = 'Go environment', runner = 'job', quickfix = false },
    {
        name = 'version',
        args = { 'version' },
        desc = 'Go version',
        runner = 'job',
        quickfix = false,
    },
    { name = 'custom…', action = 'custom', desc = 'Type any go arguments' },
}

---@param name string
---@return GolangCliEntry|nil
function M.find(name)
    for _, e in ipairs(M.cli) do
        if e.name == name then
            return e
        end
    end
    return nil
end

--- Entries whose `available` check passes.
---@return GolangCliEntry[]
function M.visible()
    return vim.tbl_filter(function(e)
        return not e.available or e.available()
    end, M.cli)
end

-- go subcommands for :Go completion.
M.subcommands = {
    'bug',
    'build',
    'clean',
    'doc',
    'env',
    'fix',
    'fmt',
    'generate',
    'get',
    'install',
    'list',
    'mod',
    'run',
    'telemetry',
    'test',
    'tool',
    'version',
    'vet',
    'work',
}

M.mod_subcommands = { 'download', 'edit', 'graph', 'init', 'tidy', 'vendor', 'verify', 'why' }
M.work_subcommands = { 'edit', 'init', 'sync', 'use', 'vendor' }

-- Short, non-interactive subcommands: run as a job in the output split.
M.job_subcommands = {
    build = true,
    clean = true,
    env = true,
    fmt = true,
    generate = true,
    get = true,
    install = true,
    list = true,
    mod = true,
    version = true,
    vet = true,
    work = true,
}

return M
