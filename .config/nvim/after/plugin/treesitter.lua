vim.treesitter.language.register("terraform", "tf")

require 'nvim-treesitter'.install {
    "c", "lua", "cpp", "vimdoc", "rust", "typescript", "javascript", "html",
    "svelte", "json", "yaml", "toml",
}

vim.api.nvim_create_autocmd('FileType', {
    callback = function(args)
        local lang = vim.treesitter.language.get_lang(args.match)
        -- start() raises an error without a parser, e.g. while the installation above still runs.
        if lang and vim.treesitter.language.add(lang) then
            vim.treesitter.start(args.buf, lang)
        end
    end,
})

require 'treesitter-context'.setup {
    max_lines = 4,
    min_window_height = 20,
}
