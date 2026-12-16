--- The life of a review on disk: its worktrees, its private refs and the file describing them.
--- Functions that change something must be called from a `plenary.async` context.

local changes = require("pr-review.changes")
local config = require("pr-review.config")
local git = require("pr-review.git")

local M = {}

---@type pr-review.Side[]
M.SIDES = { "base", "head" }

---@class pr-review.RemoteRef
---@field remote string
---@field ref string Full name on the remote, e.g. `refs/heads/main` or `refs/pull/12/head`
---@field label string For display

--- What to review. The only thing that depends on where the request came from.
---@class pr-review.Source
---@field base pr-review.RemoteRef
---@field head pr-review.RemoteRef

---@class pr-review.Review
---@field id string
---@field source pr-review.Source
---@field repository string Main checkout of the repository
---@field directory string Holds both worktrees and the review file
---@field worktrees table<pr-review.Side, string>
---@field commits table<pr-review.Side, string> What is checked out. A side is missing until ready.
---@field disposable table<pr-review.Side, string[]> Paths the worktree hook created

local FILE_NAME = "review.json"

--- Checks out `source`, or brings the existing review of the same source up to date.
---@param repository string
---@param source pr-review.Source
---@return pr-review.Review
---@return pr-review.Change[]
---@return string? warning Why the review could not be brought up to date, if so
function M.open(repository, source)
  local review = M.build(M.resolve_directory(), repository, source)
  local saved = M.read(vim.fs.joinpath(review.directory, FILE_NAME))
  if saved and M.is_complete(saved) then
    local ok, result = pcall(M.refresh, saved)
    if ok then
      return saved, result
    end
    -- Offline, or the branch was deleted after merging. What is on disk can still be read.
    return saved, M.read_changes(saved), tostring(result)
  end

  if not saved and vim.uv.fs_stat(review.directory) then
    error(
      ("%s has no readable %s. Save what you need from it and delete it."):format(
        review.directory,
        FILE_NAME
      ),
      0
    )
  end
  M.remove_leftovers(saved or review)
  local ok, result = pcall(M.create, review)
  if not ok then
    local message = tostring(result)
    local removed, reason = pcall(M.remove, review, M.read_registered(review))
    if not removed then
      message = ("%s\nRemoving the incomplete review failed too: %s"):format(message, reason)
    end
    error(message, 0)
  end
  return review, result
end

--- Git and buffer names use the real path, and both are compared with this one.
---@return string
function M.resolve_directory()
  vim.fn.mkdir(config.values.directory, "p")
  return assert(vim.uv.fs_realpath(config.values.directory))
end

---@param directory string Holds the reviews of all repositories
---@param repository string
---@param source pr-review.Source
---@return pr-review.Review
function M.build(directory, repository, source)
  local identity = vim.json.encode({
    source.base.remote,
    source.base.ref,
    source.head.remote,
    source.head.ref,
  })
  local id = M.slug(source.head.label, identity)
  local repository_name = M.slug(vim.fs.basename(repository), repository)
  local review_directory = vim.fs.joinpath(directory, repository_name, id)
  return {
    id = id,
    source = source,
    repository = repository,
    directory = review_directory,
    worktrees = {
      base = vim.fs.joinpath(review_directory, "base"),
      head = vim.fs.joinpath(review_directory, "head"),
    },
    commits = {},
    disposable = { base = {}, head = {} },
  }
end

--- A readable name that is valid both as a directory and as part of a git ref. The hash keeps
--- names apart that only differ in replaced or cut-off characters.
---@param name string
---@param identity string
---@return string
function M.slug(name, identity)
  local readable = name:gsub("[^%w_-]", "-"):sub(1, 40)
  return ("%s-%s"):format(readable, vim.fn.sha256(identity):sub(1, 8))
end

---@param review pr-review.Review
---@return boolean
function M.is_complete(review)
  return vim.iter(M.SIDES):all(function(side)
    return review.commits[side] ~= nil and vim.uv.fs_stat(review.worktrees[side]) ~= nil
  end)
end

--- Clears the way for creating a review after an earlier attempt was interrupted, or after a
--- worktree was deleted by other means.
---@param review pr-review.Review
function M.remove_leftovers(review)
  local registered = M.read_registered(review)
  local unsaved = M.read_unsaved_work(review, registered)
  if #unsaved > 0 then
    local message = "Part of this review is missing, and creating it again would delete:\n%s\n"
      .. "Save what you need from %s, then clean it up in :PRReview list."
    error(message:format(table.concat(unsaved, "\n"), review.directory), 0)
  end
  M.remove(review, registered)
end

---@param review pr-review.Review
---@return pr-review.Change[]
function M.create(review)
  local commits = M.fetch_commits(review)
  vim.fn.mkdir(review.directory, "p")
  M.write(review) -- Already now, so that an interrupted attempt can be recognised.
  for _, side in ipairs(M.SIDES) do
    local path = review.worktrees[side]
    git.add_worktree(review.repository, path, commits[side])
    if config.values.on_worktree_created then
      review.disposable[side] = config.values.on_worktree_created({
        path = path,
        side = side,
        main_worktree = review.repository,
      }) or {}
    end
    review.commits[side] = commits[side]
    M.write(review)
  end
  return M.read_changes(review)
end

--- Fetches both refs again and moves the worktrees to them.
---@param review pr-review.Review
---@return pr-review.Change[]
function M.refresh(review)
  local commits = M.fetch_commits(review)
  for _, side in ipairs(M.SIDES) do
    if commits[side] ~= review.commits[side] then
      git.checkout(review.worktrees[side], commits[side])
      review.commits[side] = commits[side]
      -- Once per side: the second checkout can fail, and the file must match the disk.
      M.write(review)
    end
  end
  return M.read_changes(review)
end

---@param review pr-review.Review
---@return table<pr-review.Side, string>
function M.fetch_commits(review)
  -- Private refs, because a pull request's ref has no remote-tracking branch, and to keep the
  -- commits from being garbage collected after a force-push.
  local refspecs = vim.defaulttable()
  for _, side in ipairs(M.SIDES) do
    local source = review.source[side]
    table.insert(refspecs[source.remote], ("+%s:%s"):format(source.ref, M.ref(review, side)))
  end
  for remote, of_remote in pairs(refspecs) do
    git.fetch(review.repository, remote, of_remote)
  end
  local base = git.read_commit(review.repository, M.ref(review, "base"))
  local head = git.read_commit(review.repository, M.ref(review, "head"))
  -- The merge base, not the tip: otherwise commits that only the base branch has would show up
  -- as if the PR had reverted them.
  local merge_base = git.read_merge_base(review.repository, base, head)
  if not merge_base then
    error(
      ("%s and %s have no common history"):format(
        review.source.base.label,
        review.source.head.label
      ),
      0
    )
  end
  return { base = merge_base, head = head }
end

---@param review pr-review.Review
---@return pr-review.Change[]
function M.read_changes(review)
  local commits = review.commits
  return changes.parse(git.read_diff_summary(review.repository, commits.base, commits.head))
end

--- The worktrees that the repository knows about.
---@param review pr-review.Review
---@return string[] paths Empty if the repository was deleted
function M.read_registered(review)
  return vim.uv.fs_stat(review.repository) and git.read_worktrees(review.repository) or {}
end

--- What removing the review would lose.
---@param review pr-review.Review
---@param registered string[]
---@return string[]
function M.read_unsaved_work(review, registered)
  local paths = {}
  for _, side in ipairs(M.SIDES) do
    -- The user has never seen a side that was still being created. Git may have been stopped
    -- halfway through it, which would make the missing files look like changes.
    local is_ready = review.commits[side] ~= nil
    if is_ready and vim.uv.fs_stat(review.worktrees[side]) then
      if vim.list_contains(registered, review.worktrees[side]) then
        for _, path in ipairs(git.read_modified_paths(review.worktrees[side])) do
          if not vim.list_contains(review.disposable[side], path) then
            table.insert(paths, vim.fs.joinpath(side, path))
          end
        end
      else
        -- Git cannot compare it with anything once the repository is gone.
        table.insert(paths, side .. " (no longer part of a repository, may contain changes)")
      end
    end
  end
  return paths
end

--- Deletes everything, including unsaved work. Also works on a review that was only partly created.
---@param review pr-review.Review
---@param registered string[]
function M.remove(review, registered)
  for _, side in ipairs(M.SIDES) do
    local path = review.worktrees[side]
    for _, disposable in ipairs(review.disposable[side]) do
      vim.fs.rm(vim.fs.joinpath(path, disposable), { recursive = true, force = true })
    end
    if vim.list_contains(registered, path) then
      git.remove_worktree(review.repository, path)
    end
    if #registered > 0 then
      git.delete_ref(review.repository, M.ref(review, side))
    end
  end
  vim.fs.rm(review.directory, { recursive = true, force = true })
  -- Succeeds only for the last review of a repository, when the directory is empty.
  vim.uv.fs_rmdir(vim.fs.dirname(review.directory))
end

---@param review pr-review.Review
---@param side pr-review.Side
---@return string
function M.ref(review, side)
  return ("refs/pr-review/%s/%s"):format(review.id, side)
end

---@param review pr-review.Review
function M.write(review)
  local path = vim.fs.joinpath(review.directory, FILE_NAME)
  -- Renamed into place, so that an interruption never leaves half a file behind.
  local file = assert(io.open(path .. ".new", "w"))
  file:write(vim.json.encode(review))
  assert(file:close())
  assert(vim.uv.fs_rename(path .. ".new", path))
end

---@param path string
---@return pr-review.Review? review Nil if the file is missing or damaged
function M.read(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local content = file:read("*a")
  file:close()
  local ok, review = pcall(vim.json.decode, content)
  return ok and review or nil
end

--- All saved reviews, of every repository.
---@return pr-review.Review[]
---@return string[] damaged Review files that could not be read
function M.read_all()
  local saved, damaged = {}, {}
  local paths = vim.fn.globpath(config.values.directory, "*/*/" .. FILE_NAME, true, true)
  for _, path in ipairs(paths) do
    local review = M.read(path)
    table.insert(review and saved or damaged, review or path)
  end
  return saved, damaged
end

---@param review pr-review.Review
---@return string
function M.describe(review)
  local source = review.source
  return ("%s: %s ← %s"):format(
    vim.fs.basename(review.repository),
    source.base.label,
    source.head.label
  )
end

return M
