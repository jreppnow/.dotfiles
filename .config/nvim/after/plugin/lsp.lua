vim.lsp.config('*', { capabilities = require('cmp_nvim_lsp').default_capabilities() })

vim.lsp.config('rust_analyzer', {
    settings = {
        ['rust-analyzer'] = {
            procMacro = { enable = true },
            check = { command = 'clippy' },
            cargo = { allFeatures = true },
        }
    }
})

-- Teaches lua_ls about the `vim` global and the runtime API, as Lua is mostly used for this config.
vim.lsp.config('lua_ls', {
    settings = {
        Lua = {
            runtime = { version = 'LuaJIT' },
            workspace = {
                checkThirdParty = false,
                library = { vim.env.VIMRUNTIME .. '/lua', vim.fn.stdpath('config') .. '/lua' },
            },
        }
    }
})

-- mason-lspconfig enables every server installed through mason, which is why there is no
-- vim.lsp.enable() in this file. It expects mason to be set up before it.
require('mason').setup()
require('mason-lspconfig').setup({ ensure_installed = { 'ts_ls', 'rust_analyzer', 'clangd', 'lua_ls' } })

vim.diagnostic.config({
    virtual_text = true,
    severity_sort = true,
    float = { border = 'rounded' },
    jump = {
        on_jump = function(_, bufnr)
            vim.diagnostic.open_float({ bufnr = bufnr, scope = 'cursor', focus = false })
        end,
    },
})

-- Declared up here because the callback below captures them; defined after it to keep reading order.
local set_keybinds, enable_format_on_save

local format_on_save = { lua_ls = 'lua', rust_analyzer = 'rust' }
local lsp_group = vim.api.nvim_create_augroup('reppnj_lsp', {})

vim.api.nvim_create_autocmd('LspAttach', {
    group = lsp_group,
    callback = function(event)
        local client = assert(vim.lsp.get_client_by_id(event.data.client_id))
        print(client.name .. ' attached to buffer, setting keybinds..!')

        set_keybinds(event.buf)
        if format_on_save[client.name] == vim.bo[event.buf].filetype then
            enable_format_on_save(client, event.buf)
        end
    end,
})

function set_keybinds(bufnr)
    local function map(mode, lhs, rhs) vim.keymap.set(mode, lhs, rhs, { buffer = bufnr }) end
    local function hover() vim.lsp.buf.hover({ border = 'rounded' }) end
    local function signature_help() vim.lsp.buf.signature_help({ border = 'rounded' }) end
    local function format_async() vim.lsp.buf.format({ async = true }) end

    map('n', 'gd', vim.lsp.buf.definition)
    map('n', 'K', hover)
    map('n', '<leader>vws', vim.lsp.buf.workspace_symbol)
    map('n', '<leader>vd', vim.diagnostic.open_float)
    map('n', '<leader>ge', function() vim.diagnostic.jump({ count = 1 }) end)
    map('n', '<leader>gpe', function() vim.diagnostic.jump({ count = -1 }) end)
    map('n', '<leader>ra', vim.lsp.buf.code_action)
    map('n', '<leader>sr', vim.lsp.buf.references)
    map({ 'n', 'v' }, '<leader>f', vim.lsp.buf.format)
    map('n', '<leader>rr', vim.lsp.buf.rename)
    map('i', '<C-h>', signature_help)

    -- The default keys of the lsp-zero plugin, kept out of habit.
    map('n', 'gD', vim.lsp.buf.declaration)
    map('n', 'gi', vim.lsp.buf.implementation)
    map('n', 'go', vim.lsp.buf.type_definition)
    map('n', 'gr', vim.lsp.buf.references)
    map('n', 'gs', signature_help)
    map('n', 'gl', vim.diagnostic.open_float)
    map('n', '<F2>', vim.lsp.buf.rename)
    map({ 'n', 'x' }, '<F3>', format_async)
    map({ 'n', 'x' }, '<F4>', vim.lsp.buf.code_action)
end

function enable_format_on_save(client, bufnr)
    vim.api.nvim_clear_autocmds({ group = lsp_group, event = 'BufWritePre', buffer = bufnr })
    vim.api.nvim_create_autocmd('BufWritePre', {
        group = lsp_group,
        buffer = bufnr,
        desc = 'Format buffer with ' .. client.name,
        callback = function()
            -- After the timeout, the file is saved unformatted. The default is only one second.
            vim.lsp.buf.format({ id = client.id, bufnr = bufnr, timeout_ms = 10000 })
        end,
    })
end
