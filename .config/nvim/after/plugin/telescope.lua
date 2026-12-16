local builtin = require('telescope.builtin')
vim.keymap.set('n', '<leader>sf', builtin.find_files, {})
vim.keymap.set('n', '<leader>sg', builtin.git_files, {})
vim.keymap.set('n', '<leader>sl', builtin.live_grep, {})
vim.keymap.set('v', '<leader>sl', function()
    -- Passed explicitly, because grep_string only picks up characterwise selections by itself.
    local selection = vim.fn.getregion(vim.fn.getpos('v'), vim.fn.getpos('.'), { type = vim.fn.mode() })
    builtin.grep_string({ search = table.concat(selection, '\n') })
end, {})
vim.keymap.set('n', '<leader>sb', builtin.git_branches, {})
vim.keymap.set('n', '<leader>sa', builtin.builtin, {})
vim.keymap.set('n', '<leader>si', builtin.lsp_implementations, {})
vim.keymap.set('n', '<leader>sr', builtin.lsp_references, {})
vim.keymap.set('n', '<leader>st', builtin.treesitter, {})
vim.keymap.set('n', '<leader>se', function() builtin.diagnostics({ severity_limit = "ERROR" }) end, {})
vim.keymap.set('n', '<leader>sd', builtin.diagnostics, {})
vim.keymap.set('n', '<leader>sD', function() builtin.diagnostics({ bufnr = 0 }) end, {})
vim.keymap.set('n', '<leader>sc', builtin.lsp_incoming_calls, {})

-- Telescope highlights a preview only if its parser is installed, so install missing ones on the way.
vim.api.nvim_create_autocmd("User", {
    pattern = "TelescopePreviewerLoaded",
    callback = function(args)
        local lang = args.data.filetype and vim.treesitter.language.get_lang(args.data.filetype)
        local treesitter = require('nvim-treesitter')
        if lang and vim.tbl_contains(treesitter.get_available(), lang) then
            treesitter.install({ lang })
        end
    end,
})
