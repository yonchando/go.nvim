-- Bottom output split for short job commands (go build, vet, mod tidy …).
-- Layout:
--   $ go build ./...  (cwd: .)
--   main.go:3:2: undefined: x              <- streamed live
--   ✔ done (exit 0)                         <- status line, always last
-- q / <Esc> hide the window but keep the result: show() / toggle() bring it
-- back. :bd discards it.
local M = {}

local ns = vim.api.nvim_create_namespace('golang_output')
local augroup = vim.api.nvim_create_augroup('golang_output', { clear = true })
local state = { buf = nil, win = nil, ctx = nil }

local function buf_valid()
    return state.buf ~= nil
        and vim.api.nvim_buf_is_valid(state.buf)
        and vim.api.nvim_buf_is_loaded(state.buf)
end

local function win_valid()
    return state.win ~= nil
        and vim.api.nvim_win_is_valid(state.win)
        and buf_valid()
        and vim.api.nvim_win_get_buf(state.win) == state.buf
end

local function set_lines(start, finish, lines)
    if not buf_valid() then
        return
    end
    vim.bo[state.buf].modifiable = true
    vim.api.nvim_buf_set_lines(state.buf, start, finish, false, lines)
    vim.bo[state.buf].modifiable = false
end

local function scroll_bottom()
    if win_valid() then
        vim.api.nvim_win_set_cursor(state.win, { vim.api.nvim_buf_line_count(state.buf), 0 })
    end
end

local function hl_line(row, group)
    vim.api.nvim_buf_set_extmark(state.buf, ns, row, 0, { line_hl_group = group })
end

local function create_buffer()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].buftype = 'nofile'
    vim.bo[buf].bufhidden = 'hide'
    vim.bo[buf].swapfile = false
    vim.bo[buf].filetype = 'golang-output'
    vim.bo[buf].modifiable = false

    require('golang.highlight').attach(buf)
    local function map(lhs, fn, desc)
        vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
    end
    map('<CR>', function()
        local ctx = state.ctx or {}
        require('golang.jump').from_line(ctx.root or vim.uv.cwd(), ctx.dir)
    end, 'Open file:line under cursor')
    map('q', M.close, 'Hide go output')
    map('<Esc>', M.close, 'Hide go output')

    -- :bd / :bw on the result forgets it.
    vim.api.nvim_create_autocmd({ 'BufDelete', 'BufWipeout' }, {
        group = augroup,
        buffer = buf,
        callback = function()
            if state.buf == buf then
                state.buf, state.win, state.ctx = nil, nil, nil
            end
        end,
    })
    return buf
end

--- Show the result buffer in a bottom split (no-op when already visible).
---@param enter? boolean focus the split
---@return boolean shown false when there is no result
function M.show(enter)
    if not buf_valid() then
        return false
    end
    if win_valid() then
        if enter then
            vim.api.nvim_set_current_win(state.win)
        end
        return true
    end
    local prev = vim.api.nvim_get_current_win()
    local size = require('golang.config').options.output.size
    vim.cmd(('botright %dsplit'):format(size))
    state.win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(state.win, state.buf)
    for opt, val in pairs({
        number = false,
        relativenumber = false,
        signcolumn = 'no',
        wrap = false,
        winfixheight = true,
    }) do
        vim.wo[state.win][opt] = val
    end
    scroll_bottom()
    if not enter and vim.api.nvim_win_is_valid(prev) then
        vim.api.nvim_set_current_win(prev)
    end
    return true
end

--- Hide the split; the result is kept.
function M.close()
    if win_valid() then
        if #vim.api.nvim_tabpage_list_wins(0) == 1 then
            -- The last window can't be closed: show the alternate buffer instead.
            vim.cmd('silent! buffer #')
        else
            pcall(vim.api.nvim_win_close, state.win, true)
        end
    end
    state.win = nil
end

--- Hide when visible, show (and focus) otherwise.
---@return boolean ok false when there is no result to show
function M.toggle()
    if win_valid() then
        M.close()
        return true
    end
    return M.show(true)
end

--- A result exists (not discarded with :bd).
function M.has()
    return buf_valid()
end

function M.visible()
    return win_valid()
end

---@return integer|nil
function M.buf()
    return buf_valid() and state.buf or nil
end

--- Start a new result (dropping the previous one) and show the command on line 1.
---@param cmd_line string
---@param ctx? { root: string, dir?: string } used by <CR> to resolve file paths
function M.open(cmd_line, ctx)
    local old, old_win = state.buf, win_valid() and state.win or nil
    state.buf = create_buffer()
    state.ctx = ctx
    local focus = require('golang.config').options.focus
    if old_win then
        vim.api.nvim_win_set_buf(old_win, state.buf)
        state.win = old_win
        if focus then
            vim.api.nvim_set_current_win(old_win)
        end
    else
        state.win = nil
        M.show(focus)
    end
    if old and vim.api.nvim_buf_is_valid(old) then
        pcall(vim.api.nvim_buf_delete, old, { force = true })
    end
    set_lines(0, -1, { '$ ' .. cmd_line, '⏳ running…' })
    hl_line(0, 'Title')
    hl_line(1, 'Comment')
end

--- Append output lines above the status line.
---@param lines string[]
function M.append(lines)
    if #lines == 0 or not buf_valid() then
        return
    end
    set_lines(-2, -2, lines)
    scroll_bottom()
end

--- Replace the status line with the exit result.
---@param code integer
function M.finish(code)
    if not buf_valid() then
        return
    end
    local last = vim.api.nvim_buf_line_count(state.buf) - 1
    vim.api.nvim_buf_clear_namespace(state.buf, ns, last, -1)
    if code == 0 then
        set_lines(-2, -1, { '✔ done (exit 0)' })
        hl_line(last, 'DiagnosticOk')
        if require('golang.config').options.output.auto_close then
            vim.defer_fn(M.close, 1000)
        end
    else
        set_lines(-2, -1, { ('✘ failed (exit %d)'):format(code) })
        hl_line(last, 'DiagnosticError')
    end
    scroll_bottom()
end

return M
