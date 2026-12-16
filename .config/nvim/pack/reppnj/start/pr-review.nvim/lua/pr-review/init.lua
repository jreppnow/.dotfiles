--- The functions behind `:PRReview`. Those listed in the help can be called from keymaps.

local async = require("plenary.async")
local config = require("pr-review.config")
local git = require("pr-review.git")
local reviews = require("pr-review.review")
local views = require("pr-review.view")

local M = {}

M.setup = config.setup

--- Starts a review, or brings the existing one of the same branches up to date.
---@param base? string `<remote>/<branch>`; asks for both branches if one is missing
---@param head? string `<remote>/<branch>`
function M.open(base, head)
  local cwd = vim.fn.getcwd()
  M.run(function()
    local repository = git.read_repository(cwd)
    if base and head then
      M.open_branches(repository, base, head)
      return
    end
    local branches = git.read_remote_branches(repository)
    local pickers = require("pr-review.pickers")
    pickers.pick_branch(branches, "Base branch", function(chosen_base)
      pickers.pick_branch(branches, "Branch to review", function(chosen_head)
        M.run(function()
          M.open_branches(repository, chosen_base, chosen_head)
        end)
      end)
    end)
  end)
end

--- Must be called from a `plenary.async` context.
---@param repository string
---@param base string
---@param head string
function M.open_branches(repository, base, head)
  local remotes = git.read_remotes(repository)
  M.open_source(repository, {
    base = M.parse_remote_branch(base, remotes),
    head = M.parse_remote_branch(head, remotes),
  })
end

--- Must be called from a `plenary.async` context.
---@param repository string
---@param source pr-review.Source
function M.open_source(repository, source)
  vim.notify(("Checking out %s and %s…"):format(source.base.label, source.head.label))
  local review, changed, warning = reviews.open(repository, source)
  views.open(review, changed)
  if warning then
    vim.notify("Showing the last known state. " .. warning, vim.log.levels.WARN)
  end
end

---@param name string
---@param remotes string[]
---@return pr-review.RemoteRef
function M.parse_remote_branch(name, remotes)
  ---@type pr-review.RemoteRef?
  local match
  for _, remote in ipairs(remotes) do
    -- Remote names may contain slashes themselves, so the longest one wins.
    if vim.startswith(name, remote .. "/") and (not match or #remote > #match.remote) then
      match = { remote = remote, ref = "refs/heads/" .. name:sub(#remote + 2), label = name }
    end
  end
  if not match then
    error(("'%s' is not of the form <remote>/<branch>"):format(name), 0)
  end
  return match
end

--- Chooses among the saved reviews, to continue one or clean it up.
function M.list()
  local saved, damaged = reviews.read_all()
  if #damaged > 0 then
    vim.notify("Cannot read " .. table.concat(damaged, ", "), vim.log.levels.WARN)
  end
  if #saved == 0 then
    vim.notify("There are no saved reviews")
    return
  end
  require("pr-review.pickers").pick_review(saved, function(review)
    M.run(function()
      M.open_source(review.repository, review.source)
    end)
  end, M.clean)
end

--- Chooses among the changed files.
function M.files()
  local view = M.require_view()
  if view then
    require("pr-review.pickers").pick_change(view, function(index)
      views.show_change(view, index)
    end)
  end
end

function M.next_file()
  local view = M.require_view()
  if view then
    views.step(view, 1)
  end
end

function M.previous_file()
  local view = M.require_view()
  if view then
    views.step(view, -1)
  end
end

function M.toggle_sync()
  local view = M.require_view()
  if view then
    vim.notify(views.toggle_sync(view) and "The sides are synced" or "The sides move separately")
  end
end

--- Fetches both branches again and shows their current state.
function M.refresh()
  local view = M.require_view()
  if not view then
    return
  end
  local review = view.review
  local before = vim.deepcopy(review.commits)
  M.run(function()
    vim.notify("Fetching…")
    local changed = reviews.refresh(review)
    if views.find(review) ~= view then
      return -- Closed in the meantime.
    end
    if vim.deep_equal(before, review.commits) then
      vim.notify("Already up to date")
      return
    end
    views.open(review, changed)
    vim.notify(("Updated to %s"):format(review.commits.head:sub(1, 8)))
  end)
end

--- Leaves the review and offers to clean up.
function M.close()
  local view = M.require_view()
  if not view then
    return
  end
  local choice = vim.fn.confirm("Remove the worktrees of this review?", "&Yes\n&No\n&Cancel", 1)
  if choice == 1 then
    M.clean(view.review)
  elseif choice == 2 then
    views.close(view)
  end
end

--- Closes the review and removes everything it created.
---@param review? pr-review.Review Defaults to the one in this tab
function M.clean(review)
  if not review then
    local view = M.require_view()
    if not view then
      return
    end
    review = view.review
  end
  M.run(function()
    local registered = reviews.read_registered(review)
    local unsaved = reviews.read_unsaved_work(review, registered)
    if #unsaved > 0 then
      local question = "The worktrees contain changes that would be lost:\n%s\nRemove anyway?"
      if vim.fn.confirm(question:format(table.concat(unsaved, "\n")), "&Yes\n&No", 2) ~= 1 then
        return
      end
    end
    local view = views.find(review)
    if view then
      views.close(view)
    end
    reviews.remove(review, registered)
    vim.notify("Removed the review of " .. review.source.head.label)
  end)
end

---@return pr-review.View?
function M.require_view()
  local view = views.current()
  if not view then
    vim.notify("There is no review in this tab", vim.log.levels.WARN)
  end
  return view
end

local busy = false

--- Runs an operation that waits for git, reporting its errors. Only one at a time, as two could
--- change the same worktrees.
---@param operation fun()
function M.run(operation)
  if busy then
    vim.notify("Another review operation is still running", vim.log.levels.WARN)
    return
  end
  busy = true
  async.run(function()
    local ok, reason = pcall(operation)
    busy = false
    if not ok then
      vim.notify(tostring(reason), vim.log.levels.ERROR)
    end
  end)
end

return M
