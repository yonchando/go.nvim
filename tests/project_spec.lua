local project = require('golang.project')
local eq = MiniTest.expect.equality

local root = vim.fn.fnamemodify('tests/fixtures/mod', ':p'):gsub('/$', '')

local T = MiniTest.new_set()

T['root'] = function()
    eq(project.root(root .. '/calc'), root)
    eq(project.root(root .. '/calc/calc_test.go'), root)
end

T['package_arg'] = function()
    eq(project.package_arg(root, root), '.')
    eq(project.package_arg(root .. '/calc', root), './calc')
end

T['test command'] = function()
    local test = require('golang.test')
    eq(
        test.command({ root = root, dir = root, pkg = './calc', select = { '-run', '^TestAdd$' } }),
        { 'go', 'test', '-v', '-count=1', '-run', '^TestAdd$', './calc' }
    )
end

return T
