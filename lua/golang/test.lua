-- go test helpers: nearest, file, package, all, path, list, last.
local config = require('golang.config')
local gotest = require('golang.gotest')
local project = require('golang.project')
local runner = require('golang.runner')

local M = {}

---@class GolangTestRun
---@field root string module root (cwd)
---@field dir string package folder
---@field pkg string package argument ("./a", "./a/...", ".")
---@field select? string[] -run / -bench flags

---@type GolangTestRun|nil
local last

local function warn(msg)
    vim.notify('go.nvim: ' .. msg, vim.log.levels.WARN)
end

local function is_test_file(path)
    return path:match('_test%.go$') ~= nil
end

--- Path to act on when none is given: the nvim-tree node, else the current file.
---@return string|nil
local function current_path()
    if vim.bo.filetype == 'NvimTree' then
        return require('golang.nvim_tree').node_path()
    end
    local name = vim.api.nvim_buf_get_name(0)
    if name ~= '' and vim.bo.buftype == '' then
        return name
    end
    return nil
end

--- Root + package for a folder; nil (with a warning) outside a module.
---@param dir string
---@param recursive? boolean
---@return GolangTestRun|nil
local function context(dir, recursive)
    local root = project.root(dir)
    if not root then
        warn('not inside a Go module (no go.mod above ' .. dir .. ')')
        return nil
    end
    local pkg = project.package_arg(dir, root)
    if recursive then
        pkg = pkg == '.' and './...' or (pkg .. '/...')
    end
    return { root = root, dir = dir, pkg = pkg }
end

--- The go test command for a run.
---@param run GolangTestRun
---@return string[]
function M.command(run)
    local cmd = project.go_cmd()
    vim.list_extend(cmd, { 'test' })
    vim.list_extend(cmd, config.options.test.args or {})
    vim.list_extend(cmd, run.select or {})
    cmd[#cmd + 1] = run.pkg
    return cmd
end

---@param run GolangTestRun
function M.exec(run)
    last = run
    -- Save edited Go buffers so go test sees them.
    pcall(vim.cmd, 'silent! wall')
    runner.run(M.command(run), {
        cwd = run.root,
        root = run.root,
        dir = run.dir,
        key = 'go test',
        restart = true,
    }, runner.kind('terminal'))
end

--- Full -run name for the cursor position, resolving table-driven cases.
---@param nodes GolangTestNode[]
---@param lines string[]
---@param lnum integer
---@return GolangTestNode|nil node, string|nil full_name
function M.resolve_nearest(nodes, lines, lnum)
    local node = gotest.node_at(nodes, lnum)
    if not node then
        return nil
    end
    if node.dynamic then
        -- Inside t.Run(tt.name, …): the case is not known, run them all.
        return node, node.full_name
    end
    -- Cursor in a test table above t.Run(tt.name, …): run that case.
    for _, child in ipairs(node.children) do
        if child.dynamic and child.field and lnum < child.lnum then
            local case = gotest.case_name(lines, lnum, child.field)
            if case then
                return node, node.full_name .. '/' .. gotest.sanitize(case)
            end
        end
    end
    return node, node.full_name
end

--- Run the test / subtest / table case under the cursor.
function M.nearest()
    local path = vim.api.nvim_buf_get_name(0)
    if not is_test_file(path) then
        return warn('not a _test.go file')
    end
    local run = context(vim.fs.dirname(path))
    if not run then
        return
    end
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local nodes = gotest.parse_lines(lines)
    local node, full_name = M.resolve_nearest(nodes, lines, vim.fn.line('.'))
    if not node then
        return warn('no test function at the cursor')
    end
    run.select = gotest.select_args(full_name, gotest.root_of(node).kind)
    M.exec(run)
end

--- Run every test of a _test.go file (a plain .go file uses its _test.go).
---@param path? string default: current file / nvim-tree node
function M.file(path)
    path = path or current_path()
    if not path then
        return warn('no file')
    end
    path = vim.fs.normalize(vim.fn.fnamemodify(path, ':p'))
    if not is_test_file(path) then
        local counterpart = path:gsub('%.go$', '_test.go')
        if not (path:match('%.go$') and vim.uv.fs_stat(counterpart)) then
            warn(vim.fs.basename(path) .. ' has no _test.go, testing its package')
            return M.package(path)
        end
        path = counterpart
    end
    local run = context(vim.fs.dirname(path))
    if not run then
        return
    end
    local select = gotest.file_args(gotest.parse_file(path))
    if not select then
        return warn('no tests in ' .. vim.fs.basename(path))
    end
    run.select = select
    M.exec(run)
end

--- Run the package of a file or folder.
---@param path? string default: current file / nvim-tree node / cwd
function M.package(path)
    path = path or current_path() or vim.uv.cwd()
    local dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
    local run = context(vim.fs.normalize(vim.fn.fnamemodify(dir, ':p')))
    if run then
        M.exec(run)
    end
end

--- go test ./... in the module of the current file.
function M.all()
    local run = context(project.current_dir())
    if run then
        run.dir = run.root
        run.pkg = './...'
        M.exec(run)
    end
end

--- Test a path: a _test.go file, a .go file (its _test.go or package), or a folder.
---@param path string
function M.path(path)
    path = vim.fs.normalize(vim.fn.fnamemodify(vim.fn.expand(path), ':p')):gsub('/$', '')
    if vim.fn.isdirectory(path) == 1 then
        local run = context(path, config.options.test.recursive_dirs)
        if run then
            M.exec(run)
        end
    elseif vim.uv.fs_stat(path) then
        M.file(path)
    else
        warn('no such file or folder: ' .. path)
    end
end

--- Test the nvim-tree node under the cursor.
function M.from_tree()
    local path = require('golang.nvim_tree').node_path()
    if not path then
        return warn('no nvim-tree node under the cursor')
    end
    M.path(path)
end

--- Re-run the last test command.
function M.last()
    if not last then
        return warn('no test run yet')
    end
    M.exec(last)
end

--- Pick a test (subtests included) and run it.
---@param scope? "file"|"package"
function M.list(scope)
    local path = current_path()
    if not path or (scope ~= 'package' and not path:match('%.go$')) then
        return warn('open a Go file first')
    end
    local dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
    local files
    if scope == 'package' then
        files = vim.fn.globpath(dir, '*_test.go', false, true)
    else
        local file = is_test_file(path) and path or path:gsub('%.go$', '_test.go')
        files = vim.uv.fs_stat(file) and { file } or {}
    end
    table.sort(files)

    local items = {}
    for _, file in ipairs(files) do
        for _, node in ipairs(gotest.flatten(gotest.parse_file(file))) do
            items[#items + 1] = {
                name = node.full_name,
                desc = scope == 'package' and vim.fs.basename(file) or node.kind,
                path = file,
                lnum = node.lnum,
                kind = gotest.root_of(node).kind,
            }
        end
    end
    if #items == 0 then
        return warn('no tests found')
    end
    require('golang.picker').select(items, { prompt = 'go test', preview = true }, function(item)
        local run = context(vim.fs.dirname(item.path))
        if run then
            run.select = gotest.select_args(item.name, item.kind)
            M.exec(run)
        end
    end)
end

return M
