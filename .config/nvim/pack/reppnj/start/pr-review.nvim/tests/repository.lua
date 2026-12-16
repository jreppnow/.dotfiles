--- A throwaway repository with a local "remote" for the tests.

local M = {}

---@class pr-review.TestRepository
---@field root string
---@field path string Main checkout

---@param cwd string
---@param ... string
---@return string
function M.git(cwd, ...)
  local command = { "git", "-c", "user.name=Test", "-c", "user.email=test@example.com", ... }
  local result = vim.system(command, { cwd = cwd }):wait()
  assert(result.code == 0, table.concat(command, " ") .. "\n" .. result.stderr)
  return vim.trim(result.stdout)
end

--- `main` has moved on since `feature/one` branched off. `feature/one` modifies, adds, deletes
--- and renames a file.
---@return pr-review.TestRepository
function M.create()
  local root = assert(vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")))
  root = assert(vim.uv.fs_mkdtemp(root .. "/pr-review-XXXXXX"))
  local path = root .. "/project"
  vim.fn.mkdir(path, "p")
  M.git(root, "init", "--quiet", "--bare", "remote.git")
  M.git(path, "init", "--quiet", "--initial-branch=main")
  -- Relative, because git resolves such a path against the directory that a command runs in.
  M.git(path, "remote", "add", "origin", "../remote.git")

  M.write(path, "modified.txt", M.numbered(40))
  M.write(path, "unchanged.txt", { "same" })
  M.write(path, "deleted.txt", { "going away" })
  M.write(path, "old name.txt", M.numbered(20))
  M.commit(path, "initial")
  M.git(path, "push", "--quiet", "origin", "main")

  M.git(path, "checkout", "--quiet", "-b", "feature/one")
  local modified = M.numbered(40)
  modified[30] = "changed"
  M.write(path, "modified.txt", modified)
  M.write(path, "added.txt", { "brand new" })
  M.git(path, "rm", "--quiet", "deleted.txt")
  M.git(path, "mv", "old name.txt", "名前.txt")
  M.commit(path, "feature")
  M.git(path, "push", "--quiet", "origin", "feature/one")

  M.git(path, "checkout", "--quiet", "main")
  M.write(path, "only-on-main.txt", { "later" })
  M.commit(path, "main moves on")
  M.git(path, "push", "--quiet", "origin", "main")
  return { root = root, path = path }
end

---@param directory string
---@param name string
---@param lines string[]
function M.write(directory, name, lines)
  vim.fn.writefile(lines, vim.fs.joinpath(directory, name))
end

---@param count integer
---@return string[]
function M.numbered(count)
  return vim.tbl_map(function(number)
    return "line " .. number
  end, vim.fn.range(1, count))
end

---@param directory string
---@param message string
function M.commit(directory, message)
  M.git(directory, "add", "--all")
  M.git(directory, "commit", "--quiet", "-m", message)
end

return M
