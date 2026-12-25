--- Ready-made functions for the `on_worktree_created` option.

local M = {}

--- Symlinks untracked paths from the main checkout, so that language servers find installed
--- dependencies without a second install. Wrong for a PR that changes those dependencies.
---@param patterns string[] Globs relative to the repository root, e.g. `packages/*/node_modules`
---@return fun(context: pr-review.WorktreeContext): string[]
function M.link_from_main(patterns)
  return function(context)
    local links = {}
    for _, pattern in ipairs(patterns) do
      for _, path in ipairs(vim.fn.globpath(context.main_worktree, pattern, true, true)) do
        local relative = assert(vim.fs.relpath(context.main_worktree, path))
        local destination = vim.fs.joinpath(context.path, relative)
        -- The PR's side may lack the package that a pattern matched, or track the path itself.
        local has_parent = vim.uv.fs_stat(vim.fs.dirname(destination)) ~= nil
        if has_parent and not vim.uv.fs_lstat(destination) then
          assert(vim.uv.fs_symlink(path, destination))
          table.insert(links, relative)
        end
      end
    end
    return links
  end
end

return M
