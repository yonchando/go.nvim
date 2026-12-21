local hl = require('golang.highlight')
local eq = MiniTest.expect.equality

local function groups(line)
    return vim.tbl_map(function(m)
        return { line:sub(m[1] + 1, m[2]), m[3] }
    end, hl.matches(line))
end

local T = MiniTest.new_set()

T['verdict lines'] = function()
    eq(groups('    --- PASS: TestDiv/whole_number (0.00s)'), {
        { '--- PASS:', 'GolangPass' },
        { 'TestDiv/whole_number', 'GolangTestName' },
        { '(0.00s)', 'GolangDuration' },
    })
    eq(groups('--- FAIL: TestAdd (0.01s)')[1], { '--- FAIL:', 'GolangFail' })
    eq(groups('--- SKIP: TestAdd (0.00s)')[1], { '--- SKIP:', 'GolangSkip' })
    eq(groups('PASS'), { { 'PASS', 'GolangPass' } })
    eq(groups('FAIL'), { { 'FAIL', 'GolangFail' } })
end

T['run lines'] = function()
    eq(groups('=== RUN   TestTable/big_one'), {
        { '=== RUN', 'GolangRun' },
        { 'TestTable/big_one', 'GolangTestName' },
    })
end

T['package summaries'] = function()
    eq(groups('ok  \texample.com/mod/calc\t0.003s\tcoverage: 80.0% of statements'), {
        { 'ok', 'GolangPass' },
        { 'example.com/mod/calc', 'GolangPackage' },
        { '0.003s', 'GolangDuration' },
        { 'coverage: 80.0%', 'GolangCoverage' },
    })
    eq(groups('FAIL\texample.com/mod/calc\t0.002s'), {
        { 'FAIL', 'GolangFail' },
        { 'example.com/mod/calc', 'GolangPackage' },
        { '0.002s', 'GolangDuration' },
    })
    eq(groups('?   \texample.com/mod\t[no test files]'), {
        { 'example.com/mod', 'GolangPackage' },
        { '[no test files]', 'GolangSkip' },
    })
end

T['file locations'] = function()
    eq(groups('    calc_test.go:7: want 3'), {
        { 'calc_test.go', 'GolangPath' },
        { 'calc_test.go', 'GolangPathUnderline' },
        { ':7', 'GolangLineNr' },
    })
    eq(groups('./calc/calc.go:3:30: undefined: c'), {
        { './calc/calc.go', 'GolangPath' },
        { './calc/calc.go', 'GolangPathUnderline' },
        { ':3:30', 'GolangLineNr' },
    })
    eq(groups('panic: boom')[1], { 'panic:', 'GolangFail' })
end

return T
