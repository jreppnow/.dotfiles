--- The review tab: one window per side, showing the two versions of one file.

local changes = require("pr-review.changes")
local config = require("pr-review.config")
local lsp = require("pr-review.lsp")
local reviews = require("pr-review.review")

local M = {}

---@class pr-review.View
---@field review pr-review.Review
---@field changes pr-review.Change[]
---@field tabpage integer
---@field windows table<pr-review.Side, integer>
---@field shown table<pr-review.Side, integer> Buffers the view last put or accepted in each window
---@field paths? table<pr-review.Side, string> Paths of the pair on display
---@field synced boolean Whether the windows scroll together and follow each other
---@field updating boolean Set while the view itself switches buffers
---@field group integer
---@field previous_directory string

---@type table<string, pr-review.View> By review directory, as ids repeat between repositories
local views = {}

local namespace = vim.api.nvim_create_namespace("pr-review")

---@param review pr-review.Review
---@param changed pr-review.Change[]
---@return pr-review.View
function M.open(review, changed)
  local existing = views[review.directory]
  if existing then
    vim.api.nvim_set_current_tabpage(existing.tabpage)
    existing.review = review
    M.refresh(existing, changed)
    return existing
  end

  local previous_directory = vim.fn.getcwd()
  vim.cmd("tab split")
  ---@type pr-review.View
  local view = {
    review = review,
    changes = changed,
    tabpage = vim.api.nvim_get_current_tabpage(),
    windows = { base = vim.api.nvim_get_current_win() },
    shown = {},
    synced = true,
    updating = false,
    group = vim.api.nvim_create_augroup("pr-review." .. review.directory, { clear = true }),
    previous_directory = previous_directory,
  }
  views[review.directory] = view
  M.watch(view)
  M.show_change(view, 1)
  return view
end

---@return pr-review.View?
function M.current()
  local tabpage = vim.api.nvim_get_current_tabpage()
  for _, view in pairs(views) do
    if view.tabpage == tabpage then
      return view
    end
  end
end

---@param review pr-review.Review
---@return pr-review.View?
function M.find(review)
  return views[review.directory]
end

---@param view pr-review.View
function M.watch(view)
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = view.group,
    callback = function(event)
      if M.locate(view, event.buf) then
        M.prepare_buffer(event.buf)
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = view.group,
    callback = function()
      local window = vim.api.nvim_get_current_win()
      -- Scheduled, so that a jump (`gd`, a picker) has placed the cursor before the other side
      -- is aligned with it.
      vim.schedule(function()
        M.follow(view, window)
      end)
    end,
  })
  vim.api.nvim_create_autocmd("TabClosed", {
    group = view.group,
    callback = function()
      if not vim.api.nvim_tabpage_is_valid(view.tabpage) then
        vim.schedule(function()
          M.close(view)
        end)
      end
    end,
  })
end

--- Shows the counterpart of a file that the user opened in one of the windows.
---@param view pr-review.View
---@param window integer
function M.follow(view, window)
  if view.updating or not view.synced or not vim.api.nvim_win_is_valid(window) then
    return
  end
  local side = view.windows.base == window and "base" or view.windows.head == window and "head"
  local buffer = vim.api.nvim_win_get_buf(window)
  if not side or view.shown[side] == buffer then
    return
  end

  local located_side, path = M.locate(view, buffer)
  if located_side then
    M.show_pair(view, M.pair(view.changes, located_side, path), located_side)
  else
    -- A library, a directory listing, ...: there is nothing to compare it with. The diff returns
    -- as soon as a file of the review is opened again.
    view.shown[side] = buffer
    view.paths = nil
    M.unbind(view)
  end
end

--- The paths that belong together when `path` is shown on `side`.
---@param changed pr-review.Change[]
---@param side pr-review.Side
---@param path string
---@return table<pr-review.Side, string>
function M.pair(changed, side, path)
  local index = changes.find(changed, side, path)
  if not index then
    return { base = path, head = path }
  end
  local change = changed[index]
  local any = change.head or change.base
  return { base = (change.base or any).path, head = (change.head or any).path }
end

---@param view pr-review.View
---@param index integer Wraps around at both ends
function M.show_change(view, index)
  if #view.changes == 0 then
    vim.notify("There are no changes between the two sides")
    M.show_pair(view, { base = "", head = "" }, "head")
    return
  end
  local change = view.changes[(index - 1) % #view.changes + 1]
  local side = change.head and "head" or "base"
  M.show_pair(view, M.pair(view.changes, side, change[side].path), side)

  vim.cmd("normal! gg")
  -- Lines that were deleted above the first one have no line of their own to highlight.
  if vim.fn.diff_hlID(1, 1) == 0 and vim.fn.diff_filler(1) == 0 then
    vim.cmd("silent! normal! ]c")
  end
end

---@param view pr-review.View
---@param offset integer
function M.step(view, offset)
  local index = M.current_index(view)
  if not index then
    -- Not looking at a changed file: start at the first or the last one.
    index = offset > 0 and 0 or 1
  end
  M.show_change(view, index + offset)
end

---@param view pr-review.View
---@return integer?
function M.current_index(view)
  local paths = M.current_paths(view)
  if not paths then
    return nil
  end
  return changes.find(view.changes, "head", paths.head)
    or changes.find(view.changes, "base", paths.base)
end

--- The file under the cursor comes first, as `view.paths` is not updated while syncing is off.
---@param view pr-review.View
---@return table<pr-review.Side, string>?
function M.current_paths(view)
  local side, path = M.locate(view, vim.api.nvim_get_current_buf())
  return side and M.pair(view.changes, side, path) or view.paths
end

---@param view pr-review.View
---@param paths table<pr-review.Side, string>
---@param focus pr-review.Side
function M.show_pair(view, paths, focus)
  view.updating = true
  M.ensure_windows(view)
  M.unbind(view)

  -- The focused side comes last: nvim-rooter changes the working directory on every BufEnter, and
  -- searches must use the side that the cursor is in.
  for _, side in ipairs({ focus == "base" and "head" or "base", focus }) do
    local window = view.windows[side]
    vim.api.nvim_set_current_win(window)
    local notice = M.describe_missing_text(view, side, paths[side])
    if notice then
      vim.api.nvim_win_set_buf(window, M.placeholder(view, side, paths[side], notice))
    else
      local file = vim.fs.joinpath(view.review.worktrees[side], paths[side])
      if vim.api.nvim_buf_get_name(0) ~= file then
        M.edit(file)
      end
    end
    view.shown[side] = vim.api.nvim_win_get_buf(window)
    vim.wo[window][0].winbar = M.winbar(view, side, paths[side])
  end

  view.paths = paths
  M.bind(view)
  view.updating = false
end

---@param file string
function M.edit(file)
  local ok, reason = pcall(vim.cmd.edit, { args = { vim.fn.fnameescape(file) } })
  if not ok then
    -- Usually an autocommand of another plugin, e.g. a missing treesitter parser. The file is
    -- loaded by then, so the diff can go on.
    vim.notify(("Opening %s: %s"):format(file, reason), vim.log.levels.WARN)
  end
end

--- Why a side has no text to show, if so.
---@param view pr-review.View
---@param side pr-review.Side
---@param path string
---@return string?
function M.describe_missing_text(view, side, path)
  if path == "" then
    return "No changes"
  end
  local index = changes.find(view.changes, side, path)
  local version = index and view.changes[index][side]
  if version and version.kind ~= "text" then
    return ("Not shown: %s"):format(version.kind)
  end
  if vim.fn.filereadable(vim.fs.joinpath(view.review.worktrees[side], path)) == 0 then
    return side == "base" and "This file is new" or "This file was deleted"
  end
end

--- An empty buffer, so that the diff marks the whole other side as added or deleted. The notice
--- is virtual text for the same reason.
---@param view pr-review.View
---@param side pr-review.Side
---@param path string
---@param notice string
---@return integer buffer
function M.placeholder(view, side, path, notice)
  local buffer = vim.fn.bufadd(M.placeholder_prefix(view.review) .. vim.fs.joinpath(side, path))
  vim.bo[buffer].buftype = "nofile"
  vim.fn.bufload(buffer)
  -- nvim-rooter reads this variable and cannot find a root itself, as there is no file.
  vim.b[buffer].root_dir = view.review.worktrees[side]
  vim.api.nvim_buf_clear_namespace(buffer, namespace, 0, -1)
  vim.api.nvim_buf_set_extmark(buffer, namespace, 0, 0, { virt_text = { { notice, "Comment" } } })
  M.prepare_buffer(buffer)
  return buffer
end

---@param review pr-review.Review
---@return string
function M.placeholder_prefix(review)
  return ("pr-review://%s/"):format(review.directory)
end

--- Read-only, because line numbers must keep matching the commit under review.
---@param buffer integer
function M.prepare_buffer(buffer)
  vim.bo[buffer].modifiable = false
  vim.bo[buffer].readonly = true
  if config.values.on_attach then
    config.values.on_attach(buffer)
  end
end

--- Splits the remaining window again if the user closed the other one.
---@param view pr-review.View
function M.ensure_windows(view)
  local base, head = view.windows.base, view.windows.head
  local has_base = base ~= nil and vim.api.nvim_win_is_valid(base)
  local has_head = head ~= nil and vim.api.nvim_win_is_valid(head)
  if not has_base and not has_head then
    base = vim.api.nvim_tabpage_get_win(view.tabpage)
    has_base = true
  end
  if not has_base then
    base = vim.api.nvim_open_win(0, false, { split = "left", win = head })
  elseif not has_head then
    head = vim.api.nvim_open_win(0, false, { split = "right", win = base })
  end
  view.windows = { base = base, head = head }
end

---@param view pr-review.View
function M.bind(view)
  for _, window in pairs(view.windows) do
    vim.api.nvim_win_call(window, vim.cmd.diffthis)
    vim.wo[window][0].scrollbind = view.synced
    vim.wo[window][0].cursorbind = view.synced
  end
end

---@param view pr-review.View
function M.unbind(view)
  for _, window in pairs(view.windows) do
    if vim.api.nvim_win_is_valid(window) then
      -- With `!`, which also forgets hidden buffers. They would stay part of the diff otherwise.
      vim.api.nvim_win_call(window, function()
        vim.cmd("diffoff!")
      end)
    end
  end
end

---@param view pr-review.View
---@return boolean synced
function M.toggle_sync(view)
  view.synced = not view.synced
  if not view.synced then
    for _, window in pairs(view.windows) do
      if vim.api.nvim_win_is_valid(window) then
        vim.wo[window][0].scrollbind = false
        vim.wo[window][0].cursorbind = false
      end
    end
    return false
  end

  -- The windows may have gone separate ways; the one with the cursor decides.
  local side, path = M.locate(view, vim.api.nvim_get_current_buf())
  if side then
    M.show_pair(view, M.pair(view.changes, side, path), side)
  elseif view.paths then
    M.show_pair(view, view.paths, "head")
  end
  return true
end

--- Shows the worktrees' new content after a refresh, staying at the same file and position.
---@param view pr-review.View
---@param changed pr-review.Change[]
function M.refresh(view, changed)
  local paths = M.current_paths(view)
  view.changes = changed
  local window = vim.api.nvim_get_current_win()
  local focus = view.windows.base == window and "base" or "head"
  M.ensure_windows(view)
  local position = vim.api.nvim_win_get_cursor(view.windows[focus])

  M.delete_buffers(view)
  if not paths or paths.head == "" then
    M.show_change(view, 1)
    return
  end
  local exists = vim.fn.filereadable(vim.fs.joinpath(view.review.worktrees.head, paths.head)) == 1
  local side = exists and "head" or "base"
  M.show_pair(view, M.pair(changed, side, paths[side]), focus)
  local last_line = vim.api.nvim_buf_line_count(0)
  vim.api.nvim_win_set_cursor(0, { math.min(position[1], last_line), position[2] })
end

--- Closes the tab, the buffers and the language servers. The worktrees stay.
---@param view pr-review.View
function M.close(view)
  if M.find(view.review) ~= view then
    return -- `:tabonly` reports each tab it closes, so this can be scheduled more than once.
  end
  views[view.review.directory] = nil
  vim.api.nvim_del_augroup_by_id(view.group)

  if vim.api.nvim_tabpage_is_valid(view.tabpage) then
    if #vim.api.nvim_list_tabpages() == 1 then
      vim.cmd.tabnew() -- The last tab cannot be closed.
    end
    vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(view.tabpage))
  end
  M.delete_buffers(view)
  lsp.release(view.review)

  -- nvim-rooter leaves the directory alone when the next buffer has no file. It would then point
  -- into a worktree that may be about to disappear.
  local directory = vim.fn.getcwd() -- Empty if the directory was deleted.
  if directory == "" or vim.fs.relpath(view.review.directory, directory) then
    local has_previous = vim.fn.isdirectory(view.previous_directory) == 1
    vim.api.nvim_set_current_dir(has_previous and view.previous_directory or vim.fs.normalize("~"))
  end
end

---@param view pr-review.View
function M.delete_buffers(view)
  local prefix = M.placeholder_prefix(view.review)
  view.updating = true
  for _, window in pairs(view.windows) do
    if vim.api.nvim_win_is_valid(window) then
      -- Deleting a buffer on display would close its window.
      vim.api.nvim_win_set_buf(window, vim.api.nvim_create_buf(false, true))
      vim.bo[vim.api.nvim_win_get_buf(window)].bufhidden = "wipe"
    end
  end
  for _, buffer in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buffer)
    if M.locate(view, buffer) or vim.startswith(name, prefix) then
      vim.api.nvim_buf_delete(buffer, { force = true })
    end
  end
  view.shown = {}
  view.updating = false
end

--- Which file of the review a buffer shows.
---@param view pr-review.View
---@param buffer integer
---@return pr-review.Side?
---@return string path Relative to the worktree; empty if the buffer is not part of the review
function M.locate(view, buffer)
  local name = vim.api.nvim_buf_get_name(buffer)
  -- relpath() takes an empty name for the working directory.
  if name ~= "" and vim.bo[buffer].buftype == "" and vim.fn.isdirectory(name) == 0 then
    for _, side in ipairs(reviews.SIDES) do
      local path = vim.fs.relpath(view.review.worktrees[side], name)
      if path then
        return side, path
      end
    end
  end
  return nil, ""
end

---@param view pr-review.View
---@param side pr-review.Side
---@param path string
---@return string
function M.winbar(view, side, path)
  local text = ("%s  %s  (%s at %s)"):format(
    side:upper(),
    path,
    side == "base" and "merge base with " .. view.review.source.base.label
      or view.review.source.head.label,
    view.review.commits[side]:sub(1, 8)
  )
  return (text:gsub("%%", "%%%%"))
end

return M
