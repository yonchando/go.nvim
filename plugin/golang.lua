if vim.g.loaded_golang_nvim then
    return
end
vim.g.loaded_golang_nvim = true

vim.api.nvim_create_user_command('Go', function(o)
    require('golang').cli(o.args)
end, {
    nargs = '*',
    desc = 'Go: pick a command, or run :Go <args>',
    complete = function(arglead, cmdline)
        return require('golang').complete(arglead, cmdline)
    end,
})

vim.api.nvim_create_user_command('GoTest', function(o)
    require('golang').test(o.args)
end, {
    nargs = '?',
    complete = function(arglead)
        return require('golang').complete_test(arglead)
    end,
    desc = 'Go test: -n nearest, -f file, -p package, -a all, -l list, -lp list package, -L last, -o show output, or a path',
})

vim.api.nvim_create_user_command('GoOutput', function()
    require('golang').output()
end, {
    desc = 'Go: show / hide the latest output (job split or terminal)',
})
