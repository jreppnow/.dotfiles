local function gh(repo) return 'https://github.com/' .. repo end

vim.pack.add({
    gh('nvim-lua/plenary.nvim'), -- used by telescope, harpoon and git-worktree
    { src = gh('nvim-telescope/telescope.nvim'), version = 'v0.2.2' },

    gh('NLKNguyen/papercolor-theme'),
    { src = gh('nvim-treesitter/nvim-treesitter'), version = 'main' },
    gh('nvim-treesitter/nvim-treesitter-context'),
    gh('mbbill/undotree'),
    gh('tpope/vim-fugitive'),
    gh('tpope/vim-surround'),
    gh('notjedi/nvim-rooter.lua'),

    -- LSP and completion
    gh('neovim/nvim-lspconfig'),
    gh('mason-org/mason.nvim'),
    gh('mason-org/mason-lspconfig.nvim'),
    gh('hrsh7th/nvim-cmp'),
    gh('hrsh7th/cmp-nvim-lsp'),
    gh('L3MON4D3/LuaSnip'),
    { src = gh('VonHeikemen/lsp-zero.nvim'), version = 'v2.x' },

    gh('nvim-tree/nvim-web-devicons'), -- used by lualine and telescope
    gh('nvim-lualine/lualine.nvim'),

    { src = gh('ThePrimeagen/harpoon'), version = 'harpoon2' },
    gh('ThePrimeagen/git-worktree.nvim'),
})

-- Parsers and the mason registry are downloaded separately, so they have to follow plugin updates.
local after_update = { ['nvim-treesitter'] = 'TSUpdate', ['mason.nvim'] = 'MasonUpdate' }
vim.api.nvim_create_autocmd('PackChanged', {
    callback = function(args)
        local command = after_update[args.data.spec.name]
        if args.data.kind == 'update' and command then vim.cmd(command) end
    end,
})
