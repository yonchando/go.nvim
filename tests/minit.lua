vim.opt.rtp:append('.')

local plugins = {
    {
        path = os.getenv('MINITEST_DIR') or '/tmp/mini.test',
        repo = 'https://github.com/echasnovski/mini.test',
    },
}

for _, plugin in ipairs(plugins) do
    if vim.fn.isdirectory(plugin.path) == 0 then
        vim.fn.system({ 'git', 'clone', '--depth', '1', plugin.repo, plugin.path })
    end
    vim.opt.rtp:append(plugin.path)
end

require('mini.test').setup({
    collect = {
        find_files = function()
            return vim.fn.globpath('tests', '**/*_spec.lua', true, true)
        end,
    },
})
