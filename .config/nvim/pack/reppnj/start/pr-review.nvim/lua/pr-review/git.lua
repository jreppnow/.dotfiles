--- Access to git. Every function that runs a command must be called from a `plenary.async`
--- context and raises git's error message on failure.

local async = require("plenary.async")
local config = require("pr-review.config")

local M = {}

--- Shared by every diff of a review, so that they agree with each other whatever the user's git
--- config says.
M.DIFF_OPTIONS = { "--find-renames", "--no-ext-diff", "--no-textconv" }

-- Declared up here because the functions below capture them; defined at the end of the file to keep
-- reading order.
local run, execute, raise, lines, system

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
---@param refspecs string[]
function M.fetch(repository, remote, refspecs)
  local arguments = { "fetch", "--no-tags", "--no-write-fetch-head", remote }
  run(repository, vim.list_extend(arguments, refspecs))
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
  local arguments = vim.list_extend({ "diff", "--raw", "--numstat", "-z" }, M.DIFF_OPTIONS)
  return run(repository, vim.list_extend(arguments, { base, head }))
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
  local output = run(worktree, {
    "status",
    "--porcelain",
    "--no-renames",
    "-z",
    -- The user's config may hide both of these, but clean-up would delete them all the same.
    "--untracked-files=normal",
    "--ignore-submodules=none",
  })
  for _, entry in ipairs(vim.split(output, "\0", { plain = true, trimempty = true })) do
    table.insert(paths, entry:sub(4))
  end
  return paths
end

--- Deletes changed and untracked files too. Without `--force`, git refuses any worktree that has an
--- initialised submodule, even an unchanged one.
---@param repository string
---@param path string
function M.remove_worktree(repository, path)
  run(repository, { "worktree", "remove", "--force", path })
end

---@param repository string
---@param ref string
function M.delete_ref(repository, ref)
  run(repository, { "update-ref", "-d", ref })
end

---@param cwd string
---@param arguments string[]
---@return string stdout
function run(cwd, arguments)
  local result = execute(cwd, arguments)
  if result.code ~= 0 then
    raise(arguments, result)
  end
  return result.stdout or ""
end

---@param cwd string
---@param arguments string[]
---@return vim.SystemCompleted
function execute(cwd, arguments)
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

---@param arguments string[]
---@param result vim.SystemCompleted
function raise(arguments, result)
  local reason = vim.trim(result.stderr or "")
  if reason == "" then
    reason = ("exit code %d"):format(result.code)
  end
  error(("git %s failed: %s"):format(arguments[1], reason), 0)
end

---@param output string
---@return string[]
function lines(output)
  return vim.split(output, "\n", { trimempty = true })
end

---@type fun(command: string[], options: vim.SystemOpts): vim.SystemCompleted
system = async.wrap(function(command, options, callback)
  local on_exit = vim.schedule_wrap(callback)
  -- It raises an error if the directory or git itself is missing. Plenary calls this function
  -- outside of the coroutine, where no caller could catch that.
  local ok, reason = pcall(vim.system, command, options, on_exit)
  if not ok then
    on_exit({ code = -1, signal = 0, stderr = tostring(reason) })
  end
end, 3)

return M
