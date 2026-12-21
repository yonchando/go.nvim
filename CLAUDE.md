# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

`go.nvim` is a Neovim (>= 0.11) plugin for the `go` CLI: everyday commands callable from keymaps, plus test helpers (nearest / file / package / path / picker list / last). Its Lua module is `golang` (not `go`, to avoid ray-x/go.nvim). telescope and nvim-tree are optional. Sibling plugins with the same structure: `../angular.nvim`, `../maven.nvim`.

## Commands

- Run all tests: `./scripts/test.sh` (`nvim --headless --noplugin -u tests/minit.lua -c "lua MiniTest.run()"`)
- One file: `nvim --headless --noplugin -u tests/minit.lua -c "lua MiniTest.run_file('tests/gotest_spec.lua')"`
- Format: `stylua .`. Check: `stylua --check .` (CI runs both the check and the tests)
- When trying things in a headless nvim, use `nvim --clean`. The user's own config installs plugins with vim.pack.

Specs are `tests/**/*_spec.lua` (mini.test, cloned to `/tmp/mini.test`). `tests/fixtures/mod` is a real Go module (`example.com/mod`) whose `calc/calc_test.go` line numbers are asserted in the specs. Update `gotest_spec.lua` if you edit it.

## Architecture

`plugin/golang.lua` only defines `:Go`, `:GoTest` and `:GoOutput`, which delegate to `require('golang')` (`init.lua`, the public API).

- `gotest.lua`: pure parsing of `_test.go` lines. A small lexer counts braces (skipping strings, runes and comments) to find Test/Benchmark/Example/Fuzz funcs and `t.Run` subtests with line ranges. Dynamic `t.Run(tt.name, …)` becomes a `dynamic` child. `case_name` finds the table row under the cursor. It also builds the `-run`/`-bench` patterns.
- `test.lua`: turns the cursor, file, folder or picker choice into a `GolangTestRun` (root, dir, pkg, select) and runs it in the terminal keyed `go test` (it always restarts).
- `runner.lua`: `run_job` streams into `output.lua`. `run_terminal` uses keyed (`terms[key]`), toggleable `:terminal` splits with a winbar showing the command. `run()` wraps both and loads quickfix on exit. `M.last` remembers the latest result for `toggle_last()` (`:GoOutput`).
- Output lifecycle: `q` only hides windows (output buffer `bufhidden=hide`, terminal buffers stay alive), and `show`/`toggle` bring them back. A `BufDelete`/`BufWipeout` autocmd on each result buffer drops its state (and stops a running terminal job), so `:bd` leaves nothing stale. Keep this invariant when touching `output.lua`/`runner.lua`.
- `quickfix.lua`: go build/vet/test output → qf items. Bare `x_test.go:N:` names are resolved against the package of the following `FAIL`/`ok <import path>` line, using the `module` from go.mod.
- `highlight.lua`: a decoration provider colors buffers with `vim.b.golang_output` (ephemeral extmarks). `matches(line)` is pure and unit-tested.
- `jump.lua`: `<CR>` on `file.go:N` in the output buffers.
- `commands.lua`: `:Go` picker entries (`run_entry(name)` looks them up), go subcommands for completion, and which subcommands run as jobs.
- `config.lua`: `options` is read globally. The README documents the defaults, so keep the two in sync.

Callbacks from `vim.system` run off the main loop, so wrap buffer/UI work in `vim.schedule`.
