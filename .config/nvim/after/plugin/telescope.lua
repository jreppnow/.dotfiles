local builtin = require('telescope.builtin')
vim.keymap.set('n', '<leader>sf', builtin.find_files, {})
vim.keymap.set('n', '<leader>sg', builtin.git_files, {})
vim.keymap.set('n', '<leader>sl', builtin.live_grep, {})
vim.keymap.set('v', '<leader>sl', function()
    local current_visual_selection = function()
        -- thanks to https://github.com/nvim-telescope/telescope.nvim/issues/1923#issuecomment-1122642431
        vim.cmd('noau normal! "vy"')
        local text = vim.fn.getreg('v')
        vim.fn.setreg('v', {})

        text = string.gsub(text, "\n", "")
        if #text > 0 then
            return text
        else
            return ''
        end
    end
    builtin.grep_string({
        default_text = current_visual_selection()
    })
end, {})
vim.keymap.set('n', '<leader>sb', builtin.git_branches, {})
vim.keymap.set('n', '<leader>sa', builtin.builtin, {})
vim.keymap.set('n', '<leader>si', builtin.lsp_implementations, {})
vim.keymap.set('n', '<leader>sr', builtin.lsp_references, {})
vim.keymap.set('n', '<leader>st', builtin.treesitter, {})
vim.keymap.set('n', '<leader>se', function() builtin.diagnostics({ severity_limit = "ERROR" }) end, {})
vim.keymap.set('n', '<leader>sd', builtin.diagnostics, {})
vim.keymap.set('n', '<leader>sle', function() builtin.diagnostics({ bufnr = 0 }) end, {})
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
