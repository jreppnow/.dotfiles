local review = require("pr-review")

review.setup({
    on_worktree_created = require("pr-review.hooks").link_from_main({
        "node_modules",
        "*/node_modules",
        "*/*/node_modules",
    }),
    on_attach = function(buffer)
        local opts = { buffer = buffer }

        vim.keymap.set("n", "<leader>cf", review.files, opts)
        vim.keymap.set("n", "]f", review.next_file, opts)
        vim.keymap.set("n", "[f", review.previous_file, opts)
        vim.keymap.set("n", "<leader>cs", review.toggle_sync, opts)
        vim.keymap.set("n", "<leader>cu", review.refresh, opts)
        vim.keymap.set("n", "<leader>cq", review.close, opts)
    end,
})

vim.keymap.set("n", "<leader>co", function() review.open() end)
vim.keymap.set("n", "<leader>cl", review.list)
