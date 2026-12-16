-- Temporary: points out keys that have moved. Delete this file once the new ones have stuck.
--
-- These are not mappings, because a mapping on <leader>rr makes <leader>r wait for a possible second
-- r, and getting rid of that wait is why the keys were moved. So this watches what is typed instead.
local moved = {
    [vim.g.mapleader .. 'rr'] = { what = 'Rename', to = '<leader>cr', lsp_only = true },
    [vim.g.mapleader .. 'ra'] = { what = 'Code action', to = '<leader>ca', lsp_only = true },
    [vim.g.mapleader .. 'sle'] = { what = 'Diagnostics of this file', to = '<leader>sD' },
}

local previous = { typed = '', at = 0, has_lsp = false }

vim.on_key(function(_, typed)
    if not typed or typed == '' then return end

    local now = vim.uv.now()
    local hint = now - previous.at < vim.o.timeoutlen and moved[previous.typed .. typed]
    local has_lsp = previous.has_lsp
    previous = { typed = typed, at = now, has_lsp = #vim.lsp.get_clients({ bufnr = 0 }) > 0 }

    if not hint or (hint.lsp_only and not has_lsp) then return end
    vim.schedule(function() vim.notify(hint.what .. ' is now ' .. hint.to, vim.log.levels.WARN) end)

    -- <leader>r has already run, so r and a would go on to edit the text: drop them. After
    -- <leader>sl, the key belongs in the search prompt that has opened.
    if hint.lsp_only then return '' end
end)
