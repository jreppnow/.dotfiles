-- luassert extends `assert` at runtime, which lua_ls cannot see.
---@diagnostic disable: undefined-field

local async = require("plenary.async")
local config = require("pr-review.config")
local hooks = require("pr-review.hooks")
local init = require("pr-review")
local repositories = require("tests.repository")
local reviews = require("pr-review.review")

local git = repositories.git

---@type fun(name: string, test: fun())
local it_async = async.tests.it

describe("review", function()
  ---@type pr-review.TestRepository
  local repository
  ---@type pr-review.Source
  local source

  before_each(function()
    repository = repositories.create()
    config.setup({ directory = repository.root .. "/reviews" })
    config.values.on_worktree_created = nil
    source = {
      base = init.parse_remote_branch("origin/main", { "origin" }),
      head = init.parse_remote_branch("origin/feature/one", { "origin" }),
    }
  end)

  after_each(function()
    vim.fs.rm(repository.root, { recursive = true })
  end)

  --- Nothing of a review may remain, neither in the repository nor on disk.
  local function assert_no_traces()
    assert.equals("", git(repository.path, "for-each-ref", "refs/pr-review"))
    assert.equals(1, #vim.split(git(repository.path, "worktree", "list"), "\n"))
    assert.same({}, vim.fn.readdir(repository.root .. "/reviews"))
  end

  it_async("compares with the merge base, not with the tip of the base branch", function()
    local review, changed = reviews.open(repository.path, source)
    assert.equals(git(repository.path, "rev-parse", "main~1"), review.commits.base)
    local statuses = {}
    for _, change in ipairs(changed) do
      statuses[(change.head or change.base).path] = change.status
    end
    assert.same({
      ["added.txt"] = "A",
      ["deleted.txt"] = "D",
      ["modified.txt"] = "M",
      ["名前.txt"] = "R",
    }, statuses)
  end)

  it_async("can review the branch that is checked out, without touching it", function()
    git(repository.path, "checkout", "--quiet", "feature/one")
    local review = reviews.open(repository.path, source)
    assert.equals(git(repository.path, "rev-parse", "HEAD"), review.commits.head)
    assert.equals("feature/one", git(repository.path, "branch", "--show-current"))
  end)

  it_async("does not run hooks that the reviewed branch ships", function()
    git(repository.path, "config", "core.hooksPath", "hooks")
    git(repository.path, "checkout", "--quiet", "feature/one")
    vim.fn.mkdir(repository.path .. "/hooks")
    local marker = repository.root .. "/hook-ran"
    local hook = repository.path .. "/hooks/post-checkout"
    vim.fn.writefile({ "#!/bin/sh", "touch '" .. marker .. "'" }, hook)
    vim.uv.fs_chmod(hook, 493) -- 0755
    repositories.commit(repository.path, "ship a hook")
    git(repository.path, "push", "--quiet", "origin", "feature/one")
    reviews.open(repository.path, source)
    assert.is_nil(vim.uv.fs_stat(marker))
  end)

  it_async("follows a force-push", function()
    local review = reviews.open(repository.path, source)
    git(repository.path, "checkout", "--quiet", "-B", "feature/one", "main")
    repositories.write(repository.path, "rewritten.txt", { "other" })
    repositories.commit(repository.path, "rewritten")
    git(repository.path, "push", "--quiet", "--force", "origin", "feature/one")

    local changed = reviews.refresh(review)
    assert.equals(git(repository.path, "rev-parse", "main"), review.commits.base)
    assert.equals(1, #changed)
    assert.equals("rewritten.txt", changed[1].head.path)
    assert.equals(review.commits.head, git(review.worktrees.head, "rev-parse", "HEAD"))
    assert.same({ review }, reviews.read_all())
  end)

  it_async("reuses the saved review of the same branches", function()
    local first = reviews.open(repository.path, source)
    local second = reviews.open(repository.path, source)
    assert.same(first, second)
  end)

  it_async("recreates a review whose worktree was deleted by hand", function()
    local review = reviews.open(repository.path, source)
    vim.fs.rm(review.worktrees.head, { recursive = true })
    reviews.open(repository.path, source)
    assert.is_true(reviews.is_complete(review))
  end)

  it_async("removes links but not what they point to", function()
    git(repository.path, "config", "core.excludesFile", "/dev/null")
    vim.fn.mkdir(repository.path .. "/node_modules")
    repositories.write(repository.path, "node_modules/kept.js", { "" })
    config.values.on_worktree_created = hooks.link_from_main({ "node_modules" })

    local review = reviews.open(repository.path, source)
    assert.equals(1, vim.fn.filereadable(review.worktrees.head .. "/node_modules/kept.js"))
    local registered = reviews.read_registered(review)
    assert.same({}, reviews.read_unsaved_work(review, registered))
    reviews.remove(review, registered)
    assert_no_traces()
    assert.equals(1, vim.fn.filereadable(repository.path .. "/node_modules/kept.js"))
  end)

  it_async("starts over after an interrupted attempt", function()
    local review = reviews.open(repository.path, source)
    -- As if nvim had quit while git was still writing the second worktree.
    review.commits.head = nil
    reviews.write(review)
    vim.fs.rm(review.worktrees.head .. "/modified.txt")
    local again = reviews.open(repository.path, source)
    assert.equals(1, vim.fn.filereadable(again.worktrees.head .. "/modified.txt"))
    assert.is_true(reviews.is_complete(again))
  end)

  it_async("does not touch a review whose file is damaged", function()
    local review = reviews.open(repository.path, source)
    repositories.write(review.directory, "review.json", { "{" })
    repositories.write(review.worktrees.head, "notes.txt", { "mine" })
    assert.is_false((pcall(reviews.open, repository.path, source)))
    assert.equals(1, vim.fn.filereadable(review.worktrees.head .. "/notes.txt"))
  end)

  it_async("leaves nothing behind when opening fails", function()
    source.head.ref = "refs/heads/missing"
    local ok, reason = pcall(reviews.open, repository.path, source)
    assert.is_false(ok)
    assert.truthy(reason:find("missing", 1, true))
    assert_no_traces()

    source.head.ref = "refs/heads/feature/one"
    config.values.on_worktree_created = function()
      error("hook failed")
    end
    assert.is_false((pcall(reviews.open, repository.path, source)))
    assert_no_traces()
  end)
end)

describe("parse_remote_branch", function()
  it("prefers the longest matching remote", function()
    local parsed = init.parse_remote_branch("team/fork/topic/x", { "team", "team/fork" })
    assert.equals("team/fork", parsed.remote)
    assert.equals("refs/heads/topic/x", parsed.ref)
  end)
end)
