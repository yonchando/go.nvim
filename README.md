# go.nvim

Go CLI helpers for Neovim (0.11+). It covers the `go` commands you run every day, each one bindable to a key, plus test helpers: list tests, run the test under the cursor, run the current file's tests, or test any path (such as the nvim-tree node under the cursor).

The Lua module is `golang` (`require('golang')`), so it does not clash with ray-x/go.nvim's `require('go')`.

- `:Go`: a picker of common go commands (run, build, test, vet, fmt, mod tidy, get, generate, lint, …).
- `:Go <args>`: run any `go` arguments from the module root, with completion.
- `:GoTest`: run the nearest test, the file, the package, everything, a path, a picked test, or the last run.

## Install

### lazy.nvim

```lua
{
  "yonchando/go.nvim",
  dependencies = {
    "nvim-telescope/telescope.nvim",   -- optional: picker + preview (falls back to vim.ui.select)
  },
  cmd = { "Go", "GoTest", "GoOutput" },
  opts = {},
}
```

### vim.pack (Neovim 0.12+)

```lua
vim.pack.add({
  -- optional: picker + preview (falls back to vim.ui.select)
  "https://github.com/nvim-lua/plenary.nvim",
  "https://github.com/nvim-telescope/telescope.nvim",
  "https://github.com/yonchando/go.nvim",
})

require("golang").setup()
```

Call `setup()` (lazy.nvim does it for you through `opts`): it enables the colored output. Without it the commands still work, but the output is plain.

## How commands run

| Kind | Where |
|---|---|
| `build`, `vet`, `fmt`, `mod …`, `get`, `install`, `generate`, `clean`, `env`, `version`, `lint` | A bottom **output split**. Line 1 is the command, output streams in live, and the last line shows `✔ done` / `✘ failed`. |
| `run`, `test` and anything else | A `:terminal` split. The winbar shows the command. Running the same command again while it's alive toggles its window. Test runs always restart in the same split. |

### Closing and reopening

The cursor moves into the output window when a command starts, so `q` or `<CR>` work right away (`focus = false` keeps it in your code).

- `q` (and `<Esc>` in the output split) **hides** the window. The result is kept, and a running command keeps running.
- `:GoOutput` / `require('golang').output()` toggles the **latest** result back, whether that's the output split or the last terminal (test run, `go run`, …).
- `:GoTest -o` / `require('golang').test_output()` toggles the `go test` terminal.
- `:bd` discards a result. On a terminal that is still running, `:bd!` stops the process as well (Neovim refuses a plain `:bd` there with E89). The next run then opens a fresh window.

When a command ends, compile errors, `vet` reports, `t.Error` locations and panic frames in your module are loaded into **quickfix** (the window is not opened by default: use `:copen`, or set `quickfix.open = true`). A clean run empties the list. In either split, `<CR>` on a `file.go:12` line opens that file at that line.

The output is **colored**: `ok` / `PASS` green, `FAIL` / `panic:` red, `SKIP` / `[no test files]` yellow, `=== RUN` dimmed, test names, packages, durations, coverage, and underlined `file.go` paths with their `:line:col`. See [Highlights](#highlights).

## Keymaps

```lua
local go = require("golang")
vim.keymap.set("n", "<leader>gb", function() go.run_entry("build") end,    { desc = "go build ./..." })
vim.keymap.set("n", "<leader>gr", function() go.run_entry("run") end,      { desc = "go run ." })
vim.keymap.set("n", "<leader>gm", function() go.cmd("mod tidy") end,       { desc = "go mod tidy" })
vim.keymap.set("n", "<leader>gv", function() go.cmd("vet ./...") end,      { desc = "go vet ./..." })
vim.keymap.set("n", "<leader>gl", function() go.run_entry("lint") end,     { desc = "golangci-lint run" })
vim.keymap.set("n", "<leader>gg", "<cmd>Go<cr>",                           { desc = "go commands" })
vim.keymap.set("n", "<leader>go", go.output,                               { desc = "go: toggle last output" })

vim.keymap.set("n", "<leader>tn", go.test_nearest, { desc = "go test: nearest" })
vim.keymap.set("n", "<leader>tf", go.test_file,    { desc = "go test: file" })
vim.keymap.set("n", "<leader>tp", go.test_package, { desc = "go test: package" })
vim.keymap.set("n", "<leader>ta", go.test_all,     { desc = "go test: ./..." })
vim.keymap.set("n", "<leader>tl", go.test_list,    { desc = "go test: pick a test" })
vim.keymap.set("n", "<leader>tL", go.test_last,    { desc = "go test: last" })
vim.keymap.set("n", "<leader>to", go.test_output,  { desc = "go test: toggle output" })
```

- `require('golang').cmd(args)` runs any go arguments (a string or a list) from the module root.
- `require('golang').run_entry(name)` runs a `:Go` picker entry by name: `run`, `run…`, `build`, `test`, `test -race`, `test -cover`, `test list…`, `vet`, `fmt`, `mod tidy`, `mod download`, `mod vendor`, `get`, `install`, `generate`, `clean -testcache`, `work sync`, `lint`, `env`, `version`, `custom…`. Entries ending in `…` ask for arguments first.

## Tests (`:GoTest`)

| Command | Lua | Runs |
|---|---|---|
| `:GoTest` / `:GoTest -n` | `test_nearest()` | The test under the cursor: a `TestX`, a `t.Run("sub", …)` subtest (nested too), or a **table-driven case**. With the cursor on a `{name: "big one", …}` row above `t.Run(tt.name, …)`, only `TestX/big_one` runs. Inside the `t.Run(tt.name, …)` body, every case runs. Benchmarks use `-bench`. |
| `:GoTest -f` | `test_file(path?)` | Every test of the current `_test.go` (Test, Fuzz seeds, Example). From `foo.go`, it uses `foo_test.go`. With no `_test.go`, it runs the package. |
| `:GoTest -p` | `test_package(path?)` | The current package. |
| `:GoTest -a` | `test_all()` | `go test ./...` |
| `:GoTest -l` | `test_list()` | Picks a test of the current file, subtests included (`TestDiv/by_one`), and runs it. Telescope previews it. |
| `:GoTest -lp` | `test_list('package')` | The same, for every `_test.go` in the package. |
| `:GoTest -L` | `test_last()` | Re-runs the last test command. |
| `:GoTest -o` | `test_output()` | Shows / hides the last test run's terminal (after `q`). |
| `:GoTest <path>` | `test_path(path)` | A `_test.go` file runs that file's tests. A `.go` file runs its `_test.go`, or the package. A folder runs `./dir/...` (or just `./dir` with `test.recursive_dirs = false`). |

Every run is `go test <test.args> [-run …] ./pkg`, started from the module root (the folder with `go.mod`). Modified buffers are saved first.

### nvim-tree

Test the file or folder under the cursor in nvim-tree:

```lua
require("nvim-tree").setup({
  on_attach = function(bufnr)
    local api = require("nvim-tree.api")
    api.config.mappings.default_on_attach(bufnr)
    vim.keymap.set("n", "<leader>tt", function() require("golang").test_from_tree() end,
      { buffer = bufnr, desc = "go test node", nowait = true })
  end,
})
```

With other explorers, pass the path yourself: `require("golang").test_path(path)`. In an nvim-tree window, `test_file()` and `test_package()` also act on the node under the cursor.

## Options (defaults)

```lua
{
  go = "go",                    -- go executable
  runner = nil,                 -- "job" | "terminal" to force one for every command
  picker = "telescope",         -- or "select"
  terminal = { position = "botright", size = 15 },
  output = { size = 10, auto_close = false },
  quickfix = { open = false },  -- true: open quickfix when a run reports errors
  highlight = true,             -- color go test / build output
  focus = true,                 -- move the cursor into the output window on run
  test = {
    args = { "-v", "-count=1" },-- added to every go test run
    recursive_dirs = true,      -- :GoTest <dir> tests ./dir/...
  },
  lint = { cmd = { "golangci-lint", "run" } },
}
```

## Highlights

Highlighting is enabled by `setup()`, so call it (or set `opts` in lazy.nvim). All groups are defined with `default = true`. Override them in your colorscheme or after `setup()`.

| Group | Default link | Used for |
|---|---|---|
| `GolangPass` | `DiagnosticOk` | `ok`, `PASS`, `--- PASS:` |
| `GolangFail` | `DiagnosticError` | `FAIL`, `--- FAIL:`, `panic:`, `[build failed]` |
| `GolangSkip` | `DiagnosticWarn` | `--- SKIP:`, `[no test files]` |
| `GolangRun` | `Comment` | `=== RUN`, `=== PAUSE`, `=== CONT` |
| `GolangTestName` | `@function` | `TestX/sub` |
| `GolangPackage` | `@module` | `example.com/pkg` |
| `GolangPath` | `@string.special.path` | `foo_test.go` (also underlined by `GolangPathUnderline`) |
| `GolangLineNr` | `@number` | `:12:3` |
| `GolangDuration` | `Comment` | `(0.01s)`, `0.003s`, `(cached)` |
| `GolangCoverage` | `@number` | `coverage: 81.2%` |

## Development

```sh
./scripts/test.sh     # mini.test specs (clones mini.test into /tmp on first run)
stylua --check .
```
