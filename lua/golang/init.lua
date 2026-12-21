local config = require('golang.config')
local project = require('golang.project')
local commands = require('golang.commands')
local runner = require('golang.runner')

local M = {}

---@param opts? GolangConfig
function M.setup(opts)
    config.setup(opts)
    require('golang.highlight').setup()
end

local function split_args(s)
    s = vim.trim(s or '')
    return s == '' and {} or vim.split(s, '%s+')
end

--- Root to run in (module root, else cwd) and the folder for "here" commands.
---@param here? boolean
local function locate(here)
    local dir = project.current_dir()
    local root = project.root(dir) or vim.uv.cwd()
    return root, here and dir or root
end

--- Run raw go arguments: short subcommands as a job, the rest in a terminal.
---@param args string[]
---@param opts? { here?: boolean }
local function run_args(args, opts)
    opts = opts or {}
    local root, cwd = locate(opts.here)
    local sub = args[1]
    local cmd = project.go_cmd()
    vim.list_extend(cmd, args)
    local preferred = commands.job_subcommands[sub] and 'job' or 'terminal'
    runner.run(cmd, {
        cwd = cwd,
        root = root,
        dir = cwd,
        insert = sub == 'run',
    }, runner.kind(preferred))
end

---@param entry GolangCliEntry
---@param extra? string[]
local function exec_entry(entry, extra)
    local root, cwd = locate(entry.here)
    local cmd
    if entry.command then
        cmd = entry.command()
    else
        cmd = project.go_cmd()
        vim.list_extend(cmd, entry.args or {})
    end
    vim.list_extend(cmd, extra or {})
    runner.run(cmd, {
        cwd = cwd,
        root = root,
        dir = cwd,
        insert = entry.insert,
        quickfix = entry.quickfix,
        key = entry.prompt and ('go:' .. entry.name) or nil,
        restart = entry.prompt ~= nil,
    }, runner.kind(entry.runner))
end

---@param entry GolangCliEntry
local function run_entry(entry)
    if entry.action == 'test_list' then
        return M.test_list()
    end
    if entry.action == 'custom' then
        return vim.ui.input({ prompt = 'go ' }, function(input)
            local args = split_args(input)
            if #args > 0 then
                run_args(args)
            end
        end)
    end
    if entry.prompt then
        return vim.ui.input({ prompt = entry.prompt }, function(input)
            if input ~= nil then
                exec_entry(entry, split_args(input))
            end
        end)
    end
    exec_entry(entry)
end

--- :Go [args]: no args opens the command picker, otherwise runs `go <args>`.
---@param args? string
function M.cli(args)
    local list = split_args(args)
    if #list > 0 then
        return run_args(list)
    end
    require('golang.picker').select(commands.visible(), { prompt = 'go' }, run_entry)
end

--- Run go arguments directly, for keymaps: require('golang').cmd('mod tidy').
---@param args string|string[]
function M.cmd(args)
    if type(args) == 'string' then
        args = split_args(args)
    end
    run_args(args)
end

--- Run a picker entry by name, for keymaps: require('golang').run_entry('build').
---@param name string
function M.run_entry(name)
    local entry = commands.find(name)
    if not entry then
        vim.notify('go.nvim: no command named ' .. name, vim.log.levels.WARN)
        return
    end
    run_entry(entry)
end

-- Tests -----------------------------------------------------------------------

function M.test_nearest()
    require('golang.test').nearest()
end

---@param path? string
function M.test_file(path)
    require('golang.test').file(path)
end

---@param path? string
function M.test_package(path)
    require('golang.test').package(path)
end

function M.test_all()
    require('golang.test').all()
end

---@param path string
function M.test_path(path)
    require('golang.test').path(path)
end

function M.test_from_tree()
    require('golang.test').from_tree()
end

---@param scope? "file"|"package"
function M.test_list(scope)
    require('golang.test').list(scope)
end

function M.test_last()
    require('golang.test').last()
end

--- Toggle the latest result (output split or terminal); q hides it again.
function M.output()
    if not runner.toggle_last() then
        vim.notify('go.nvim: no go output to show', vim.log.levels.WARN)
    end
end

--- Toggle the go test terminal.
function M.test_output()
    if not runner.toggle_terminal('go test') then
        vim.notify('go.nvim: no go test output to show', vim.log.levels.WARN)
    end
end

M.test_flags = {
    ['-n'] = M.test_nearest,
    ['-f'] = M.test_file,
    ['-p'] = M.test_package,
    ['-a'] = M.test_all,
    ['-l'] = M.test_list,
    ['-lp'] = function()
        M.test_list('package')
    end,
    ['-L'] = M.test_last,
    ['-o'] = M.test_output,
}

--- :GoTest [flag|path]
---@param arg? string
function M.test(arg)
    arg = vim.trim(arg or '')
    if arg == '' then
        return M.test_nearest()
    end
    local fn = M.test_flags[arg]
    if fn then
        return fn()
    end
    if vim.startswith(arg, '-') then
        vim.notify(
            'go.nvim: :GoTest unknown flag ' .. arg .. ' (use -n -f -p -a -l -lp -L -o or a path)',
            vim.log.levels.WARN
        )
        return
    end
    M.test_path(arg)
end

-- Completion -------------------------------------------------------------------

local function filter(list, lead)
    return vim.tbl_filter(function(s)
        return vim.startswith(s, lead)
    end, list)
end

--- Completion for :Go.
function M.complete(arglead, cmdline)
    local words = vim.split(cmdline, '%s+', { trimempty = true })
    local nargs = #words - (arglead == '' and 0 or 1) -- completed words incl. command name
    if nargs <= 1 then
        return filter(commands.subcommands, arglead)
    end
    if nargs == 2 and words[2] == 'mod' then
        return filter(commands.mod_subcommands, arglead)
    end
    if nargs == 2 and words[2] == 'work' then
        return filter(commands.work_subcommands, arglead)
    end
    return filter({ './...', '.' }, arglead)
end

--- Completion for :GoTest: flags, then file / folder paths.
function M.complete_test(arglead)
    if vim.startswith(arglead, '-') then
        local flags = vim.tbl_keys(M.test_flags)
        table.sort(flags)
        return filter(flags, arglead)
    end
    return vim.fn.getcompletion(arglead, 'file')
end

return M
