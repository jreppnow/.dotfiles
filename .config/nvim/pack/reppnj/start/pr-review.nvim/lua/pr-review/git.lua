--- Access to git. Every function that runs a command must be called from a `plenary.async`
--- context and raises git's error message on failure.

local async = require("plenary.async")
local config = require("pr-review.config")

local M = {}

---@type fun(command: string[], options: vim.SystemOpts): vim.SystemCompleted
local system = async.wrap(function(command, options, callback)
  vim.system(command, options, vim.schedule_wrap(callback))
end, 3)

---@param arguments string[]
---@param result vim.SystemCompleted
local function raise(arguments, result)
  local reason = vim.trim(result.stderr or "")
  if reason == "" then
    reason = ("exit code %d"):format(result.code)
  end
  error(("git %s failed: %s"):format(arguments[1], reason), 0)
end

---@param cwd string
---@param arguments string[]
---@return vim.SystemCompleted
local function execute(cwd, arguments)
  -- A relative core.hooksPath (as husky sets it) resolves inside the new worktree, so checking
  -- out a PR would run the hooks that this PR ships.
  local command = vim.list_extend({ "git", "-c", "core.hooksPath=/dev/null" }, arguments)
  return system(command, {
    cwd = cwd,
    timeout = config.values.git_timeout_ms,
    -- There is no terminal to answer a credential prompt on; fail instead of hanging.
    env = { GIT_TERMINAL_PROMPT = "0" },
  })
end

---@param cwd string
---@param arguments string[]
---@return string stdout
local function run(cwd, arguments)
  local result = execute(cwd, arguments)
  if result.code ~= 0 then
    raise(arguments, result)
  end
  return result.stdout or ""
end

---@param output string
---@return string[]
local function lines(output)
  return vim.split(output, "\n", { trimempty = true })
end

--- The main checkout stands for the repository. Commands run there rather than in the worktree the
--- user started from, because that one may be deleted during a review. Not in `.git` either: git
--- resolves a remote with a relative path against the current directory.
---@param cwd string Any directory inside the repository
---@return string
function M.read_repository(cwd)
  return M.read_worktrees(cwd)[1]
end

---@param repository string
---@return string[] paths The main checkout comes first
function M.read_worktrees(repository)
  local paths = {}
  local output = run(repository, { "worktree", "list", "--porcelain", "-z" })
  for _, field in ipairs(vim.split(output, "\0", { plain = true })) do
    local path = field:match("^worktree (.+)$")
    if path then
      table.insert(paths, path)
    end
  end
  return paths
end

---@param repository string
---@return string[]
function M.read_remotes(repository)
  return lines(run(repository, { "remote" }))
end

---@param repository string
---@return string[] branches As `<remote>/<branch>`, most recently updated first
function M.read_remote_branches(repository)
  local output = run(repository, {
    "for-each-ref",
    "--sort=-committerdate",
    "--format=%(refname:lstrip=2)%09%(symref)",
    "refs/remotes",
  })
  local branches = {}
  for _, line in ipairs(lines(output)) do
    -- Symbolic refs such as origin/HEAD only repeat another branch.
    local branch = line:match("^([^\t]+)\t$")
    if branch then
      table.insert(branches, branch)
    end
  end
  return branches
end

---@param repository string
---@param remote string
---@param source string Full ref name on the remote
---@param destination string Full local ref name
function M.fetch(repository, remote, source, destination)
  run(repository, {
    "fetch",
    "--no-tags",
    "--no-write-fetch-head",
    remote,
    ("+%s:%s"):format(source, destination),
  })
end

---@param repository string
---@param ref string
---@return string commit
function M.read_commit(repository, ref)
  return vim.trim(run(repository, { "rev-parse", "--verify", ref .. "^{commit}" }))
end

---@param repository string
---@param left string
---@param right string
---@return string? commit Nil when the histories are unrelated
function M.read_merge_base(repository, left, right)
  local arguments = { "merge-base", left, right }
  local result = execute(repository, arguments)
  if result.code == 0 then
    return vim.trim(result.stdout)
  end
  if result.code ~= 1 then -- 1 means that there is no common ancestor.
    raise(arguments, result)
  end
end

--- Output for `pr-review.changes`.parse().
---@param repository string
---@param base string
---@param head string
---@return string
function M.read_diff_summary(repository, base, head)
  return run(repository, {
    "diff",
    "--raw",
    "--numstat",
    "-z",
    "--find-renames",
    "--no-ext-diff",
    "--no-textconv",
    base,
    head,
  })
end

---@param repository string
---@param path string
---@param commit string
function M.add_worktree(repository, path, commit)
  run(repository, { "worktree", "add", "--detach", path, commit })
end

---@param worktree string
---@param commit string
function M.checkout(worktree, commit)
  run(worktree, { "checkout", "--detach", commit })
end

---@param worktree string
---@return string[] paths Changed and untracked, but not ignored, paths
function M.read_modified_paths(worktree)
  local paths = {}
  local output = run(worktree, { "status", "--porcelain", "--no-renames", "-z" })
  for _, entry in ipairs(vim.split(output, "\0", { plain = true, trimempty = true })) do
    table.insert(paths, entry:sub(4))
  end
  return paths
end

---@param repository string
---@param path string
---@param force boolean Delete changed and untracked files too
function M.remove_worktree(repository, path, force)
  local arguments = { "worktree", "remove" }
  if force then
    table.insert(arguments, "--force")
  end
  run(repository, vim.list_extend(arguments, { path }))
end

---@param repository string
---@param ref string
function M.delete_ref(repository, ref)
  run(repository, { "update-ref", "-d", ref })
end

return M
