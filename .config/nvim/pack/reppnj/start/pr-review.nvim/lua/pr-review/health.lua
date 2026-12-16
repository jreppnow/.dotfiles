local config = require("pr-review.config")

local M = {}

function M.check()
  vim.health.start("pr-review")

  -- vim.fs.relpath() and vim.fs.rm() came with 0.11.
  if vim.fn.has("nvim-0.11") == 1 then
    vim.health.ok(("Nvim %s"):format(vim.version()))
  else
    vim.health.error("Nvim 0.11 or newer is required")
  end

  -- `worktree list -z`, the newest option in use, came with git 2.36.
  local version = vim.version.parse(vim.fn.system({ "git", "--version" }))
  if version and vim.version.ge(version, { 2, 36, 0 }) then
    vim.health.ok(("git %s"):format(version))
  else
    vim.health.error("git 2.36 or newer is required")
  end

  for _, name in ipairs({ "plenary", "telescope" }) do
    if pcall(require, name) then
      vim.health.ok(name .. " is installed")
    else
      vim.health.error(name .. " is missing")
    end
  end

  if pcall(require, "nvim-rooter") then
    vim.health.ok("nvim-rooter is installed")
  else
    vim.health.warn("nvim-rooter is missing", {
      "Without it the working directory does not follow the cursor, so searches do not either.",
    })
  end

  vim.health.info("Worktrees are kept in " .. config.values.directory)
end

return M
