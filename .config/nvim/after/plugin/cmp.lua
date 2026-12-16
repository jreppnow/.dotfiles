local cmp = require('cmp')
local select = { behavior = cmp.SelectBehavior.Select }

cmp.setup({
    sources = { { name = 'nvim_lsp' } },
    -- <Tab> and <S-Tab> are left out on purpose: nvim uses them to jump between snippet placeholders.
    mapping = {
        ['<C-p>'] = cmp.mapping.select_prev_item(select),
        ['<C-n>'] = cmp.mapping.select_next_item(select),
        ['<Up>'] = cmp.mapping.select_prev_item(select),
        ['<Down>'] = cmp.mapping.select_next_item(select),
        ['<C-y>'] = cmp.mapping.confirm({ select = true }),
        ['<C-Space>'] = cmp.mapping.complete(),
        ['<C-e>'] = cmp.mapping(function()
            if cmp.visible() then cmp.abort() else cmp.complete() end
        end),
        ['<C-d>'] = cmp.mapping.scroll_docs(4),
        ['<C-u>'] = cmp.mapping.scroll_docs(-4),
    },
})
