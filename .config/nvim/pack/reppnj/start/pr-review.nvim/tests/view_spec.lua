-- luassert extends `assert` at runtime, which lua_ls cannot see.
---@diagnostic disable: undefined-field

local async = require("plenary.async")
local config = require("pr-review.config")
local init = require("pr-review")
local repositories = require("tests.repository")
local reviews = require("pr-review.review")
local views = require("pr-review.view")

---@type fun(name: string, test: fun())
local it_async = async.tests.it

describe("view", function()
  ---@type pr-review.TestRepository
  local repository
  ---@type pr-review.View
  local view

  ---@param name string
  local function index_of(name)
    for index, change in ipairs(view.changes) do
      if (change.head or change.base).path == name then
        return index
      end
    end
  end

  ---@param side pr-review.Side
  local function shown(side)
    return vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(view.windows[side]))
  end

  ---@param side pr-review.Side
  ---@param path string
  local function edit(side, path)
    vim.api.nvim_set_current_win(view.windows[side])
    vim.cmd.edit(vim.fn.fnameescape(path))
    async.util.scheduler() -- Following is scheduled too.
    async.util.scheduler()
  end

  before_each(function()
    vim.o.hidden = true
    require("nvim-rooter").setup({ rooter_patterns = { ".git" } })
    repository = repositories.create()
    config.setup({ directory = repository.root .. "/reviews" })
    vim.api.nvim_set_current_dir(repository.path)
    async.util.block_on(function()
      local review, changed = reviews.open(repository.path, {
        base = init.parse_remote_branch("origin/main", { "origin" }),
        head = init.parse_remote_branch("origin/feature/one", { "origin" }),
      })
      view = views.open(review, changed)
    end, 10000)
  end)

  after_each(function()
    if views.find(view.review) then
      views.close(view)
    end
    -- nvim-rooter would enter the deleted repository through buffers that are left over.
    vim.cmd("silent! %bwipeout!")
    vim.api.nvim_set_current_dir("/")
    vim.fs.rm(repository.root, { recursive = true })
  end)

  it_async("shows both versions read-only, at the first difference", function()
    views.show_change(view, index_of("modified.txt"))
    assert.equals(view.review.worktrees.base .. "/modified.txt", shown("base"))
    assert.equals(view.review.worktrees.head .. "/modified.txt", shown("head"))
    assert.equals(30, vim.api.nvim_win_get_cursor(0)[1])
    for _, window in pairs(view.windows) do
      assert.is_true(vim.wo[window].diff and vim.wo[window].scrollbind)
      assert.is_false(vim.bo[vim.api.nvim_win_get_buf(window)].modifiable)
    end
  end)

  it_async("moves the working directory with the cursor, also on placeholders", function()
    views.show_change(view, index_of("added.txt"))
    assert.equals(view.review.worktrees.head, vim.fn.getcwd())
    vim.api.nvim_set_current_win(view.windows.base)
    assert.equals(view.review.worktrees.base, vim.fn.getcwd())
    views.show_change(view, index_of("deleted.txt"))
    assert.equals(view.review.worktrees.base, vim.fn.getcwd())
    vim.api.nvim_set_current_win(view.windows.head)
    assert.equals(view.review.worktrees.head, vim.fn.getcwd())
  end)

  it_async("opens the counterpart of a file, also if it was renamed", function()
    edit("base", view.review.worktrees.base .. "/old name.txt")
    assert.equals(view.review.worktrees.head .. "/名前.txt", shown("head"))
    assert.equals(view.windows.base, vim.api.nvim_get_current_win())
    edit("head", view.review.worktrees.head .. "/unchanged.txt")
    assert.equals(view.review.worktrees.base .. "/unchanged.txt", shown("base"))
  end)

  it_async("pauses the diff for files outside the review", function()
    views.show_change(view, index_of("modified.txt"))
    edit("head", repository.path .. "/unchanged.txt")
    assert.is_false(vim.wo[view.windows.base].diff)
    assert.is_true(vim.bo.modifiable)
    edit("head", view.review.worktrees.head .. "/modified.txt")
    assert.is_true(vim.wo[view.windows.base].diff and vim.wo[view.windows.head].diff)
  end)

  it_async("does not take an empty buffer for a file of the review", function()
    views.show_change(view, index_of("modified.txt"))
    vim.cmd.enew()
    assert.is_nil((views.locate(view, vim.api.nvim_get_current_buf())))
  end)

  it_async("lets the sides move separately until synced again", function()
    views.show_change(view, index_of("modified.txt"))
    views.toggle_sync(view)
    edit("head", view.review.worktrees.head .. "/unchanged.txt")
    assert.equals(view.review.worktrees.base .. "/modified.txt", shown("base"))
    views.toggle_sync(view)
    assert.equals(view.review.worktrees.base .. "/unchanged.txt", shown("base"))
    assert.is_true(vim.wo[view.windows.base].scrollbind)
  end)

  it_async("steps through all files and wraps around", function()
    views.show_change(view, 1)
    for _ = 1, #view.changes do
      views.step(view, 1)
    end
    assert.equals(1, views.current_index(view))
    views.step(view, -1)
    assert.equals(#view.changes, views.current_index(view))
  end)

  it_async("steps on from the file under the cursor while the sides move separately", function()
    views.show_change(view, 1)
    views.toggle_sync(view)
    edit("head", view.review.worktrees.head .. "/modified.txt")
    views.step(view, 1)
    assert.equals(index_of("modified.txt") % #view.changes + 1, views.current_index(view))
  end)

  it_async("can stop syncing after a window was closed", function()
    vim.api.nvim_win_close(view.windows.base, true)
    assert.is_false(views.toggle_sync(view))
  end)

  it_async("starts at the top if the first lines were deleted", function()
    local git = repositories.git
    git(repository.path, "checkout", "--quiet", "feature/one")
    local lines = vim.list_slice(repositories.numbered(40), 3)
    lines[30] = "changed"
    repositories.write(repository.path, "modified.txt", lines)
    repositories.commit(repository.path, "delete the first lines")
    git(repository.path, "push", "--quiet", "origin", "feature/one")
    views.open(view.review, reviews.refresh(view.review))
    views.show_change(view, index_of("modified.txt"))
    assert.equals(1, vim.api.nvim_win_get_cursor(0)[1])
  end)

  it_async("restores a window that was closed", function()
    vim.api.nvim_win_close(view.windows.base, true)
    views.step(view, 1)
    assert.is_true(vim.api.nvim_win_is_valid(view.windows.base))
    assert.is_true(
      vim.api.nvim_win_get_position(view.windows.base)[2]
        < vim.api.nvim_win_get_position(view.windows.head)[2]
    )
  end)

  it_async("shows new content after a refresh, at the same place", function()
    views.show_change(view, index_of("modified.txt"))
    local git = repositories.git
    git(repository.path, "checkout", "--quiet", "feature/one")
    local lines = repositories.numbered(40)
    lines[31] = "changed again"
    repositories.write(repository.path, "modified.txt", lines)
    repositories.commit(repository.path, "more")
    git(repository.path, "push", "--quiet", "origin", "feature/one")

    local changed = reviews.refresh(view.review)
    views.open(view.review, changed)
    assert.equals(view.review.worktrees.head .. "/modified.txt", shown("head"))
    assert.equals("changed again", vim.fn.getline(31))
    assert.equals(30, vim.api.nvim_win_get_cursor(0)[1])
    assert.is_false(vim.bo.modifiable)
  end)

  it_async("leaves no buffers behind and returns to the old directory", function()
    local tabs = #vim.api.nvim_list_tabpages()
    views.step(view, 1)
    views.close(view)
    assert.equals(tabs - 1, #vim.api.nvim_list_tabpages())
    for _, buffer in ipairs(vim.api.nvim_list_bufs()) do
      local name = vim.api.nvim_buf_get_name(buffer)
      assert.is_nil(name:find(view.review.id, 1, true))
    end
    assert.equals(repository.path, vim.fn.getcwd())
  end)
end)
