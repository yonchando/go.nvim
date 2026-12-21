local M = {}

local width = 16

local function format(item)
    if item.desc and item.desc ~= '' then
        return ('%-' .. width .. 's %s'):format(item.name, item.desc)
    end
    return item.name
end

--- Pick one item ({ name, desc? }) with a Telescope dropdown or vim.ui.select.
---@param items table[]
--- Items with `path` and `lnum` get a file preview in Telescope when `opts.preview`.
---@param opts { prompt: string, preview?: boolean }
---@param on_choice fun(item: table)
function M.select(items, opts, on_choice)
    width = 16
    for _, item in ipairs(items) do
        width = math.max(width, vim.fn.strdisplaywidth(item.name))
    end
    local want_tel = require('golang.config').options.picker == 'telescope'
    if not (want_tel and pcall(require, 'telescope')) then
        vim.ui.select(items, { prompt = opts.prompt, format_item = format }, function(item)
            if item then
                on_choice(item)
            end
        end)
        return
    end

    local pickers = require('telescope.pickers')
    local finders = require('telescope.finders')
    local conf = require('telescope.config').values
    local actions = require('telescope.actions')
    local action_state = require('telescope.actions.state')
    local themes = require('telescope.themes')

    local theme = opts.preview and {} or themes.get_dropdown({})
    pickers
        .new(theme, {
            prompt_title = opts.prompt,
            finder = finders.new_table({
                results = items,
                entry_maker = function(item)
                    return {
                        value = item,
                        display = format(item),
                        ordinal = item.name,
                        filename = item.path,
                        lnum = item.lnum,
                    }
                end,
            }),
            sorter = conf.generic_sorter({}),
            previewer = opts.preview and conf.grep_previewer({}) or nil,
            attach_mappings = function(prompt_bufnr)
                actions.select_default:replace(function()
                    local entry = action_state.get_selected_entry()
                    actions.close(prompt_bufnr)
                    if entry then
                        -- Defer so follow-up vim.ui.input isn't swallowed by the closing picker.
                        vim.schedule(function()
                            on_choice(entry.value)
                        end)
                    end
                end)
                return true
            end,
        })
        :find()
end

return M
