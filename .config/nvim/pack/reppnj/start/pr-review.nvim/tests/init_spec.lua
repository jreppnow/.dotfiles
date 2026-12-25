-- luassert extends `assert` at runtime, which lua_ls cannot see.
---@diagnostic disable: undefined-field

local config = require("pr-review.config")
local git_access = require("pr-review.git")
local init = require("pr-review")
local repositories = require("tests.repository")
local reviews = require("pr-review.review")
local views = require("pr-review.view")

local git = repositories.git

describe("pr-review", function()
  local original = { notify = vim.notify, confirm = vim.fn.confirm }
  ---@type pr-review.TestRepository
  local repository
  ---@type string[]
  local errors
  ---@type string[]
  local questions
  local answer

  before_each(function()
    vim.o.hidden = true
    repository = repositories.create()
    config.setup({ directory = repository.root .. "/reviews" })
    config.values.on_worktree_created = nil
    vim.api.nvim_set_current_dir(repository.path)
    errors, questions, answer = {}, {}, 1
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(message, level)
      if level == vim.log.levels.ERROR then
        table.insert(errors, message)
      end
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.confirm = function(question)
      table.insert(questions, question)
      return answer
    end
  end)

  after_each(function()
    vim.notify, vim.fn.confirm = original.notify, original.confirm
    vim.cmd("tabnew | silent! tabonly!") -- The current tab may be a review too.
    vim.wait(50)
    vim.cmd("silent! %bwipeout!")
    vim.api.nvim_set_current_dir("/")
    vim.fs.rm(repository.root, { recursive = true })
  end)

  --- Runs an operation to its end. Operations are exclusive, so a second one starts only then.
  ---@param operation fun()
  local function finish(operation)
    operation()
    local finished = false
    vim.wait(10000, function()
      init.run(function()
        finished = true
      end)
      return finished
    end, 20)
    assert.is_true(finished)
  end

  ---@return pr-review.View
  local function open()
    finish(function()
      init.open("origin/main", "origin/feature/one")
    end)
    return assert(views.current(), table.concat(errors, "\n"))
  end

  it("keeps reviews of the same branches in two repositories apart", function()
    local first = open()
    local other = repositories.create()
    vim.api.nvim_set_current_dir(other.path)
    local second = open()
    assert.are_not.equal(first, second)
    assert.equals(repository.path, first.review.repository)
    assert.equals(other.path, second.review.repository)
    vim.fs.rm(other.root, { recursive = true })
  end)

  it("reports a directory that is gone and stays usable", function()
    finish(function()
      init.run(function()
        git_access.read_repository(repository.root .. "/gone")
      end)
    end)
    assert.equals(1, #errors)
  end)

  it("does not recreate an incomplete review that contains work", function()
    local review = open().review
    views.close(assert(views.current()))
    vim.fs.rm(review.worktrees.base, { recursive = true })
    repositories.write(review.worktrees.head, "notes.txt", { "mine" })
    finish(function()
      init.open("origin/main", "origin/feature/one")
    end)
    assert.equals(1, vim.fn.filereadable(review.worktrees.head .. "/notes.txt"))
    assert.truthy(errors[1]:find("head/notes.txt", 1, true))
  end)

  it("asks before clean-up deletes work", function()
    git(repository.path, "config", "status.showUntrackedFiles", "no")
    local review = open().review
    repositories.write(review.worktrees.head, "notes.txt", { "mine" })
    -- The other worktree being gone must not hide the work in this one.
    vim.fs.rm(review.worktrees.base, { recursive = true })

    answer = 2
    finish(init.clean)
    assert.truthy(questions[1]:find("head/notes.txt", 1, true))
    assert.equals(1, vim.fn.filereadable(review.worktrees.head .. "/notes.txt"))
    answer = 1
    finish(init.clean)
    assert.is_nil(vim.uv.fs_stat(review.directory))
    assert.same({}, errors)
  end)

  it("cleans up after the repository was deleted", function()
    local review = open().review
    vim.fs.rm(repository.path, { recursive = true })
    finish(init.clean)
    assert.equals(1, #questions) -- Git can no longer tell whether there is work in them.
    assert.is_nil(vim.uv.fs_stat(review.directory))
    assert.same({}, errors)
  end)

  it("cleans up worktrees with submodules", function()
    local allow = { "-c", "protocol.file.allow=always" }
    git(repository.path, "checkout", "--quiet", "feature/one")
    local add = vim.list_extend(vim.deepcopy(allow), { "submodule", "add", "--quiet" })
    git(repository.path, unpack(vim.list_extend(add, { repository.root .. "/remote.git", "sub" })))
    repositories.commit(repository.path, "submodule")
    git(repository.path, "push", "--quiet", "origin", "feature/one")
    local review = open().review
    local init_command = vim.list_extend(vim.deepcopy(allow), { "submodule", "update", "--init" })
    git(review.worktrees.head, unpack(init_command))
    finish(init.clean)
    assert.same({}, errors)
    assert.same({}, questions)
    assert.is_nil(vim.uv.fs_stat(review.directory))
  end)

  it("reopens a review whose branch is gone from the remote", function()
    local review = open().review
    views.close(assert(views.current()))
    git(repository.path, "push", "--quiet", "origin", "--delete", "feature/one")
    assert.equals(review.commits.head, open().review.commits.head)
  end)

  it("does not bring a closed review back when a refresh ends", function()
    local view = open()
    view.review.commits.head = "outdated" -- An unchanged review would not be shown again anyway.
    finish(function()
      init.refresh()
      views.close(view)
    end)
    assert.is_nil(views.current())
  end)

  it("lists the other reviews if one cannot be read", function()
    local review = open().review
    local broken = vim.fs.dirname(review.directory) .. "/broken"
    vim.fn.mkdir(broken)
    vim.fn.writefile({ "{" }, broken .. "/review.json")
    assert.equals(1, #reviews.read_all())
  end)
end)
