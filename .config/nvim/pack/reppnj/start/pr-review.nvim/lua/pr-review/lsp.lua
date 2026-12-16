local M = {}

--- Stops the servers that run for this review's worktrees. `vim.lsp.enable()` starts one for each
--- project root, so none of them serves another project.
---@param review pr-review.Review
function M.release(review)
  local stopped = {}
  for _, client in ipairs(vim.lsp.get_clients()) do
    if client.root_dir and vim.fs.relpath(review.directory, client.root_dir) then
      client:stop(true)
      table.insert(stopped, client)
    end
  end
  -- A server that is still running could write into a worktree while it is being deleted.
  vim.wait(2000, function()
    return vim.iter(stopped):all(function(client)
      return client:is_stopped()
    end)
  end)
end

return M
