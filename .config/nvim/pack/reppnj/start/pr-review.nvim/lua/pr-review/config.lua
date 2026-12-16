local M = {}

---@class pr-review.WorktreeContext
---@field path string Root of the new worktree
---@field side pr-review.Side
---@field main_worktree string Root of the repository's main checkout

---@class pr-review.Config
---@field directory string Where worktrees are kept. Must lie outside the repositories: tools that search upwards for a project root (Cargo workspaces, for example) would otherwise find the main checkout.
---@field git_timeout_ms integer Upper limit for a single git command
---@field on_worktree_created? fun(context: pr-review.WorktreeContext): string[]? Prepares a new worktree. Runs in a `plenary.async` context. Returns paths, relative to the worktree, that clean-up deletes.
---@field on_attach? fun(buffer: integer) Called for every buffer of a review, e.g. to set keymaps

---@class pr-review.Options: pr-review.Config
---@field directory? string
---@field git_timeout_ms? integer

---@type pr-review.Config
M.values = {
  directory = vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "pr-review"),
  git_timeout_ms = 120000,
}

---@param options? pr-review.Options
function M.setup(options)
  M.values = vim.tbl_extend("force", M.values, options or {})
  M.values.directory = vim.fs.normalize(M.values.directory)
end

return M
