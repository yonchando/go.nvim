local config = require('golang.config')

local M = {}

local function strip_ansi(s)
    return (s:gsub('\27%[[%d;?]*[%a]', ''):gsub('\r', ''))
end

---@class GolangRunOpts
---@field cwd string
---@field root string module root, for paths and quickfix
---@field dir? string package folder (resolves bare test file names)
---@field on_exit? fun(code: integer, lines: string[])
---@field quickfix? boolean load quickfix from the output (default true)

--- Run a short command as a job, streaming output into the bottom split.
---@param cmd string[]
---@param opts GolangRunOpts
function M.run_job(cmd, opts)
    M.last = { kind = 'job' }
    local output = require('golang.output')
    local project = require('golang.project')
    output.open(
        ('%s  (cwd: %s)'):format(table.concat(cmd, ' '), project.relative(opts.cwd, opts.root)),
        { root = opts.root, dir = opts.dir }
    )

    local collected = {}
    local function handler()
        local pending = ''
        return function(_, data)
            local lines
            if data then
                lines = vim.split(pending .. data, '\n', { plain = true })
                pending = table.remove(lines)
            elseif pending ~= '' then
                lines, pending = { pending }, ''
            else
                return
            end
            for i, l in ipairs(lines) do
                lines[i] = strip_ansi(l)
                collected[#collected + 1] = lines[i]
            end
            vim.schedule(function()
                output.append(lines)
            end)
        end
    end

    local ok, err = pcall(vim.system, cmd, {
        cwd = opts.cwd,
        text = true,
        stdout = handler(),
        stderr = handler(),
    }, function(res)
        vim.schedule(function()
            output.finish(res.code)
            if opts.on_exit then
                opts.on_exit(res.code, collected)
            end
        end)
    end)
    if not ok then
        output.append({ tostring(err) })
        output.finish(127)
    end
end

-- Terminals keyed by command string (or opts.key), so re-running toggles the same one.
---@type table<string, { buf: integer, win?: integer, job?: integer, running: boolean, winbar?: string }>
local terms = {}

--- What ran last: 'job' (output split) or a terminal key. Used to reopen it.
---@type { kind: "job" }|{ kind: "terminal", key: string }|nil
M.last = nil

local function open_window(entry, size)
    local t = config.options.terminal
    vim.cmd(('%s %dsplit'):format(t.position, size or t.size))
    local win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(win, entry.buf)
    vim.wo[win].number = false
    vim.wo[win].relativenumber = false
    vim.wo[win].signcolumn = 'no'
    vim.wo[win].winfixheight = true
    if entry.winbar then
        vim.wo[win].winbar = entry.winbar
    end
    entry.win = win
    return win
end

local function term_valid(entry)
    return entry ~= nil and vim.api.nvim_buf_is_valid(entry.buf)
end

local function term_visible(entry)
    return term_valid(entry)
        and entry.win ~= nil
        and vim.api.nvim_win_is_valid(entry.win)
        and vim.api.nvim_win_get_buf(entry.win) == entry.buf
end

local function hide_window(win)
    if #vim.api.nvim_tabpage_list_wins(0) == 1 then
        vim.cmd('silent! buffer #')
    else
        pcall(vim.api.nvim_win_hide, win)
    end
end

--- Lines of a terminal buffer without the trailing blank rows and exit banner.
local function term_lines(buf)
    if not vim.api.nvim_buf_is_valid(buf) then
        return {}
    end
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    while #lines > 0 and (lines[#lines] == '' or lines[#lines]:match('^%[Process exited')) do
        table.remove(lines)
    end
    return lines
end

--- Drop the blank rows a finished terminal is padded with (to the window
--- height) so the output ends at its last line.
local function trim_terminal(entry)
    local buf = entry.buf
    if not vim.api.nvim_buf_is_valid(buf) then
        return
    end
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local last = #lines
    while last > 0 and lines[last]:match('^%s*$') do
        last = last - 1
    end
    if last == #lines or last == 0 then
        return
    end
    vim.bo[buf].modifiable = true
    pcall(vim.api.nvim_buf_set_lines, buf, last, -1, false, {})
    vim.bo[buf].modifiable = false
    if term_visible(entry) then
        pcall(vim.api.nvim_win_set_cursor, entry.win, { last, 0 })
    end
end

--- A terminal result exists for `key` (not discarded with :bd).
---@param key string
function M.has_terminal(key)
    return term_valid(terms[key])
end

--- Show the terminal of `key` (focusing it); false when there is none.
---@param key string
---@return boolean
function M.show_terminal(key)
    local entry = terms[key]
    if not term_valid(entry) then
        return false
    end
    if term_visible(entry) then
        vim.api.nvim_set_current_win(entry.win)
    else
        open_window(entry)
        vim.cmd('normal! G')
    end
    return true
end

--- Hide the terminal of `key` when visible, show it otherwise.
---@param key string
---@return boolean ok false when there is no terminal for `key`
function M.toggle_terminal(key)
    local entry = terms[key]
    if term_visible(entry) then
        hide_window(entry.win)
        entry.win = nil
        return true
    end
    return M.show_terminal(key)
end

---@class GolangTermOpts: GolangRunOpts
---@field key? string reuse key (default: the command line)
---@field insert? boolean enter insert mode (interactive programs)
---@field restart? boolean stop a running job for the key and start over

--- Run a long-running / interactive command in a :terminal split.
--- Running the same command again while it's alive toggles its window,
--- unless `restart` is set. `q` hides the window and keeps the result;
--- :bd! stops the job and discards it.
---@param cmd string[]
---@param opts GolangTermOpts
---@return integer|nil buf the terminal buffer
function M.run_terminal(cmd, opts)
    local key = opts.key or table.concat(cmd, ' ')
    local t = terms[key]
    if t and not term_valid(t) then
        t, terms[key] = nil, nil
    end
    M.last = { kind = 'terminal', key = key }

    if t and t.running and opts.restart then
        pcall(vim.fn.jobstop, t.job)
        t.running = false
    end

    if t and t.running then
        M.toggle_terminal(key)
        return t.buf
    end

    -- Reuse the old window if a finished terminal for this key is still visible.
    local prev_win = vim.api.nvim_get_current_win()
    local win = term_visible(t) and t.win or nil
    if win then
        vim.api.nvim_set_current_win(win)
    end
    local old_buf = t and t.buf

    local buf = vim.api.nvim_create_buf(false, false)
    local entry = { buf = buf, running = true }
    entry.winbar = '%#Title#$ '
        .. table.concat(cmd, ' '):gsub('%%', '%%%%')
        .. '%#Comment#  (cwd: '
        .. require('golang.project').relative(opts.cwd, opts.root or opts.cwd):gsub('%%', '%%%%')
        .. ')'
    if win then
        vim.api.nvim_win_set_buf(win, buf)
        vim.wo[win].winbar = entry.winbar
        entry.win = win
    else
        win = open_window(entry)
    end
    terms[key] = entry
    if old_buf and vim.api.nvim_buf_is_valid(old_buf) then
        pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
    end

    local job = vim.fn.jobstart(cmd, {
        cwd = opts.cwd,
        term = true,
        on_exit = function(_, code)
            entry.running = false
            vim.schedule(function()
                trim_terminal(entry)
                if opts.on_exit and terms[key] == entry then
                    opts.on_exit(code, term_lines(buf))
                end
            end)
        end,
    })
    if job <= 0 then
        entry.running = false
        vim.notify('go.nvim: failed to start ' .. table.concat(cmd, ' '), vim.log.levels.ERROR)
        return buf
    end
    entry.job = job
    vim.b[buf].golang_cmd = key
    require('golang.highlight').attach(buf)

    local function map(lhs, fn, desc)
        vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
    end
    map('<CR>', function()
        require('golang.jump').from_line(opts.root or opts.cwd, opts.dir)
    end, 'Open file:line under cursor')
    map('q', function()
        if term_visible(entry) then
            hide_window(entry.win)
        else
            hide_window(vim.api.nvim_get_current_win())
        end
        entry.win = nil
    end, 'Hide go output')

    -- :bd! / :bw! on the terminal: stop the job and forget it.
    vim.api.nvim_create_autocmd({ 'BufDelete', 'BufWipeout' }, {
        group = vim.api.nvim_create_augroup('golang_term_' .. buf, { clear = true }),
        buffer = buf,
        callback = function()
            if entry.running then
                entry.running = false
                pcall(vim.fn.jobstop, entry.job)
            end
            if terms[key] == entry then
                terms[key] = nil
            end
        end,
    })

    if opts.insert then
        vim.cmd.startinsert()
    else
        vim.cmd('normal! G')
        -- focus = false: keep editing where you were; the output streams on its own.
        if not config.options.focus and vim.api.nvim_win_is_valid(prev_win) then
            vim.api.nvim_set_current_win(prev_win)
        end
    end
    return buf
end

--- Toggle the latest result: the output split or the last terminal.
---@return boolean ok false when there is nothing to show
function M.toggle_last()
    local last = M.last
    if last and last.kind == 'terminal' and M.has_terminal(last.key) then
        return M.toggle_terminal(last.key)
    end
    if last and last.kind == 'job' and require('golang.output').has() then
        return require('golang.output').toggle()
    end
    -- The latest one was discarded: fall back to whatever is left.
    if require('golang.output').has() then
        return require('golang.output').toggle()
    end
    for k in pairs(terms) do
        if M.has_terminal(k) then
            return M.toggle_terminal(k)
        end
    end
    return false
end

--- Pick a runner: forced config value > entry preference > default.
---@param preferred? "job"|"terminal"
function M.kind(preferred)
    return config.options.runner or preferred or 'terminal'
end

--- Run `cmd` with the runner `kind`, loading quickfix from the output when it ends.
---@param cmd string[]
---@param opts GolangTermOpts
---@param kind "job"|"terminal"
function M.run(cmd, opts, kind)
    local user_exit = opts.on_exit
    local title = table.concat(cmd, ' ')
    opts = vim.tbl_extend('force', opts, {
        on_exit = function(code, lines)
            local n = 0
            if opts.quickfix ~= false then
                n = require('golang.quickfix').load(
                    lines,
                    { root = opts.root, dir = opts.dir },
                    title
                )
            end
            if code ~= 0 and n == 0 and kind == 'job' then
                vim.notify(
                    ('go.nvim: %s failed (exit %d)'):format(title, code),
                    vim.log.levels.WARN
                )
            end
            if user_exit then
                user_exit(code, lines)
            end
        end,
    })
    if kind == 'job' then
        M.run_job(cmd, opts)
    else
        M.run_terminal(cmd, opts)
    end
end

return M
