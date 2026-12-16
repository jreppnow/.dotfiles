if vim.g.loaded_pr_review then
  return
end
vim.g.loaded_pr_review = true

-- Requires are inside the functions so that defining the command does not load the plugin.
---@type table<string, fun(arguments: string[])>
local subcommands = {
  open = function(arguments)
    require("pr-review").open(arguments[1], arguments[2])
  end,
  list = function()
    require("pr-review").list()
  end,
  files = function()
    require("pr-review").files()
  end,
  next = function()
    require("pr-review").next_file()
  end,
  previous = function()
    require("pr-review").previous_file()
  end,
  sync = function()
    require("pr-review").toggle_sync()
  end,
  refresh = function()
    require("pr-review").refresh()
  end,
  close = function()
    require("pr-review").close()
  end,
  clean = function()
    require("pr-review").clean()
  end,
}

---@param lead string
---@param line string
---@return string[]
local function complete(lead, line)
  local words = vim.split(vim.trim(line:sub(1, #line - #lead)), "%s+")
  local candidates = {}
  if #words == 1 then
    candidates = vim.tbl_keys(subcommands)
    table.sort(candidates)
  elseif words[2] == "open" and #words < 4 then
    local git = require("pr-review.git")
    local cwd = vim.fn.getcwd()
    local ok, branches = pcall(require("plenary.async").util.block_on, function()
      return git.read_remote_branches(git.read_repository(cwd))
    end)
    candidates = ok and branches or {}
  end
  return vim.tbl_filter(function(candidate)
    return vim.startswith(candidate, lead)
  end, candidates)
end

vim.api.nvim_create_user_command("PRReview", function(command)
  local name = command.fargs[1]
  local subcommand = subcommands[name]
  if not subcommand then
    vim.notify(("Unknown subcommand '%s'"):format(name), vim.log.levels.ERROR)
    return
  end
  subcommand(vim.list_slice(command.fargs, 2))
end, { nargs = "+", complete = complete, desc = "Review the changes between two branches" })
