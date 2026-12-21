local qf = require('golang.quickfix')
local eq = MiniTest.expect.equality

local root = vim.fn.fnamemodify('tests/fixtures/mod', ':p'):gsub('/$', '')

local function simplify(items)
    return vim.tbl_map(function(i)
        return { i.filename:sub(#root + 2), i.lnum, i.col, i.text }
    end, items)
end

local T = MiniTest.new_set()

T['module_path'] = function()
    eq(qf.module_path(root), 'example.com/mod')
end

T['build errors'] = function()
    local items = qf.parse({
        '# example.com/mod/calc',
        'calc/calc.go:3:30: undefined: c',
        './main.go:5:2: declared and not used: x',
    }, { root = root })
    eq(simplify(items), {
        { 'calc/calc.go', 3, 30, 'undefined: c' },
        { 'main.go', 5, 2, 'declared and not used: x' },
    })
end

T['test failures resolve to the package of the summary line'] = function()
    local items = qf.parse({
        '=== RUN   TestAdd',
        '    calc_test.go:7: want 3',
        '--- FAIL: TestAdd (0.00s)',
        'FAIL',
        'FAIL\texample.com/mod/calc\t0.002s',
        'ok  \texample.com/mod\t0.001s',
    }, { root = root })
    eq(simplify(items), { { 'calc/calc_test.go', 7, 0, 'want 3' } })
end

T['panic frames inside the module only'] = function()
    local items = qf.parse({
        'panic: runtime error: integer divide by zero',
        '\t/usr/lib/go/src/testing/testing.go:1792 +0x1d',
        '\t' .. root .. '/calc/calc.go:5 +0x1d',
    }, { root = root, dir = root .. '/calc' })
    eq(simplify(items), { { 'calc/calc.go', 5, 0, 'panic' } })
end

T['passing run gives no items'] = function()
    eq(qf.parse({ 'PASS', 'ok  \texample.com/mod/calc\t0.002s' }, { root = root }), {})
end

return T
