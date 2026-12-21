local gotest = require('golang.gotest')
local eq = MiniTest.expect.equality

local fixture = 'tests/fixtures/mod/calc/calc_test.go'
local lines = vim.fn.readfile(fixture)

local function summary(nodes)
    return vim.tbl_map(function(n)
        return { n.full_name, n.kind, n.lnum, n.end_lnum }
    end, gotest.flatten(nodes))
end

local T = MiniTest.new_set()

T['parse_lines'] = MiniTest.new_set()

T['parse_lines']['finds funcs, subtests and ranges'] = function()
    eq(summary(gotest.parse_lines(lines)), {
        { 'TestAdd', 'test', 5, 9 },
        { 'TestDiv', 'test', 11, 20 },
        { 'TestDiv/whole_number', 'subtest', 12, 16 },
        { 'TestDiv/by_one', 'subtest', 17, 19 },
        { 'TestDiv/by_one/nested', 'subtest', 18, 18 },
        { 'TestTable', 'test', 22, 43 },
        { 'BenchmarkAdd', 'benchmark', 49, 53 },
        { 'ExampleAdd', 'example', 55, 57 },
    })
end

T['parse_lines']['keeps dynamic t.Run as a child'] = function()
    local nodes = gotest.parse_lines(lines)
    local child = nodes[3].children[1]
    eq({ child.dynamic, child.field, child.lnum, child.end_lnum }, { true, 'name', 37, 41 })
end

T['func_name'] = function()
    eq({ gotest.func_name('func TestX(t *testing.T) {') }, { 'TestX', 'test' })
    eq({ gotest.func_name('func Test_x(t *testing.T) {') }, { 'Test_x', 'test' })
    eq({ gotest.func_name('func Test(t *testing.T) {') }, { 'Test', 'test' })
    eq({ gotest.func_name('func FuzzParse(f *testing.F) {') }, { 'FuzzParse', 'fuzz' })
    eq(gotest.func_name('func Testing(t *testing.T) {'), nil)
    eq(gotest.func_name('func (s *S) TestX(t *testing.T) {'), nil)
end

T['node_at'] = function()
    local nodes = gotest.parse_lines(lines)
    eq(gotest.node_at(nodes, 7).full_name, 'TestAdd')
    eq(gotest.node_at(nodes, 14).full_name, 'TestDiv/whole_number')
    eq(gotest.node_at(nodes, 18).full_name, 'TestDiv/by_one/nested')
    eq(gotest.node_at(nodes, 10), nil)
    eq(gotest.node_at(nodes, 51).full_name, 'BenchmarkAdd')
end

T['case_name'] = function()
    eq(gotest.case_name(lines, 28, 'name'), 'small')
    eq(gotest.case_name(lines, 29, 'name'), 'big one') -- on the "{" line
    eq(gotest.case_name(lines, 32, 'name'), 'big one') -- below the name
    eq(gotest.case_name(lines, 24, 'name'), nil) -- struct type
end

T['patterns'] = function()
    eq(gotest.name_pattern('TestX/a_b'), '^TestX$/^a_b$')
    eq(gotest.regex_escape('a.b(c)*'), 'a\\.b\\(c\\)\\*')
    eq(gotest.select_args('TestX', 'test'), { '-run', '^TestX$' })
    eq(gotest.select_args('BenchmarkX', 'benchmark'), { '-run', '^$', '-bench', '^BenchmarkX$' })
    eq(
        gotest.file_args(gotest.parse_lines(lines)),
        { '-run', '^(TestAdd|TestDiv|TestTable|ExampleAdd)$' }
    )
    eq(
        gotest.file_args(gotest.parse_lines({ 'func BenchmarkA(b *testing.B) {', '}' })),
        { '-run', '^$', '-bench', '^(BenchmarkA)$' }
    )
    eq(gotest.file_args({}), nil)
end

T['resolve_nearest'] = function()
    local test = require('golang.test')
    local nodes = gotest.parse_lines(lines)
    local function name(lnum)
        local _, full = test.resolve_nearest(nodes, lines, lnum)
        return full
    end
    eq(name(28), 'TestTable/small')
    eq(name(31), 'TestTable/big_one')
    eq(name(39), 'TestTable') -- inside t.Run(tt.name): all cases
    eq(name(22), 'TestTable')
    eq(name(13), 'TestDiv/whole_number')
end

return T
