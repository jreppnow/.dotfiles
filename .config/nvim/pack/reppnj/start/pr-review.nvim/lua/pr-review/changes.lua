--- What differs between the two sides of a review. Pure functions, no I/O.

local M = {}

---@alias pr-review.Side "base"|"head"

---@class pr-review.FileVersion
---@field path string Relative to the worktree
---@field kind "text"|"binary"|"submodule"|"symlink"

---@class pr-review.Change
---@field status string Git's one-letter status, e.g. `M` or `R`
---@field base? pr-review.FileVersion Nil when the file was added
---@field head? pr-review.FileVersion Nil when the file was deleted
---@field additions integer
---@field deletions integer

---@type table<string, "submodule"|"symlink">
local KIND_BY_MODE = { ["160000"] = "submodule", ["120000"] = "symlink" }

--- Parses `git diff --raw --numstat -z`. Both formats in one call, because only `--raw` has the
--- file modes and only `--numstat` tells binary files apart.
---@param output string
---@return pr-review.Change[]
function M.parse(output)
  local fields = vim.split(output, "\0", { plain = true })
  local changes = {}
  ---@type table<string, pr-review.Change>
  local by_path = {}
  local position = 1

  local function take()
    local field = fields[position]
    position = position + 1
    return field
  end

  while fields[position] and fields[position] ~= "" do
    local field = take()
    local base_mode, head_mode, status = field:match("^:(%d+) (%d+) %x+ %x+ (%a)")
    if status then
      local base_path = take()
      local head_path = status == "R" and take() or base_path
      local change = { status = status, additions = 0, deletions = 0 }
      if status ~= "A" then
        change.base = { path = base_path, kind = KIND_BY_MODE[base_mode] or "text" }
      end
      if status ~= "D" then
        change.head = { path = head_path, kind = KIND_BY_MODE[head_mode] or "text" }
      end
      table.insert(changes, change)
      by_path[head_path] = change
    else
      local additions, deletions, path = field:match("^(%S+)\t(%S+)\t(.*)$")
      if path == "" then -- A rename: the old and the new path follow as separate fields.
        take()
        path = take()
      end
      local change = by_path[path]
      if additions == "-" then
        for _, version in pairs({ change.base, change.head }) do
          version.kind = version.kind == "text" and "binary" or version.kind
        end
      else
        change.additions = assert(tonumber(additions))
        change.deletions = assert(tonumber(deletions))
      end
    end
  end
  return changes
end

---@param changes pr-review.Change[]
---@param side pr-review.Side
---@param path string
---@return integer? index
function M.find(changes, side, path)
  for index, change in ipairs(changes) do
    if change[side] and change[side].path == path then
      return index
    end
  end
end

---@param change pr-review.Change
---@return string
function M.describe_path(change)
  local base, head = change.base, change.head
  if base and head and base.path ~= head.path then
    return ("%s → %s"):format(base.path, head.path)
  end
  return (head or base).path
end

return M
