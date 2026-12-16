--- Telescope pickers.

local action_state = require("telescope.actions.state")
local actions = require("telescope.actions")
local changes = require("pr-review.changes")
local finders = require("telescope.finders")
local pickers = require("telescope.pickers")
local previewer_utils = require("telescope.previewers.utils")
local previewers = require("telescope.previewers")
local reviews = require("pr-review.review")
local telescope_config = require("telescope.config").values

local M = {}

---@param branches string[]
---@param title string
---@param on_choice fun(branch: string)
function M.pick_branch(branches, title, on_choice)
  pickers
    .new({}, {
      prompt_title = title,
      finder = finders.new_table({ results = branches }),
      sorter = telescope_config.generic_sorter({}),
      attach_mappings = function(prompt)
        actions.select_default:replace(function()
          local entry = action_state.get_selected_entry()
          actions.close(prompt)
          if entry then
            on_choice(entry.value)
          end
        end)
        return true
      end,
    })
    :find()
end

---@param view pr-review.View
---@param on_choice fun(index: integer)
function M.pick_change(view, on_choice)
  pickers
    .new({}, {
      prompt_title = ("Changed files (%d)"):format(#view.changes),
      default_selection_index = require("pr-review.view").current_index(view),
      finder = finders.new_table({
        results = view.changes,
        ---@param change pr-review.Change
        entry_maker = function(change)
          local path = changes.describe_path(change)
          return {
            value = change,
            ordinal = path,
            display = ("%s  %s  +%d -%d"):format(
              change.status,
              path,
              change.additions,
              change.deletions
            ),
          }
        end,
      }),
      sorter = telescope_config.file_sorter({}),
      previewer = M.diff_previewer(view.review),
      attach_mappings = function(prompt)
        actions.select_default:replace(function()
          local entry = action_state.get_selected_entry()
          actions.close(prompt)
          if entry then
            on_choice(entry.index)
          end
        end)
        return true
      end,
    })
    :find()
end

---@param review pr-review.Review
---@return table previewer
function M.diff_previewer(review)
  return previewers.new_buffer_previewer({
    title = "Diff",
    get_buffer_by_name = function(_, entry)
      return entry.ordinal
    end,
    define_preview = function(self, entry)
      ---@type pr-review.Change
      local change = entry.value
      local command = { "git", "diff", "--no-color", "--no-ext-diff", "--find-renames" }
      vim.list_extend(command, { review.commits.base, review.commits.head, "--" })
      for _, side in ipairs(reviews.SIDES) do
        if change[side] then
          -- `literal`, because paths may contain glob characters.
          table.insert(command, ":(top,literal)" .. change[side].path)
        end
      end
      previewer_utils.job_maker(command, self.state.bufnr, {
        value = entry.ordinal,
        bufname = self.state.bufname,
        cwd = review.repository,
        callback = function(buffer)
          if vim.api.nvim_buf_is_valid(buffer) then
            previewer_utils.regex_highlighter(buffer, "diff")
          end
        end,
      })
    end,
  })
end

---@param saved pr-review.Review[]
---@param on_open fun(review: pr-review.Review)
---@param on_clean fun(review: pr-review.Review)
function M.pick_review(saved, on_open, on_clean)
  pickers
    .new({}, {
      prompt_title = "Reviews (<CR> open, <C-d> clean up)",
      finder = finders.new_table({
        results = saved,
        ---@param review pr-review.Review
        entry_maker = function(review)
          local description = reviews.describe(review)
          return { value = review, ordinal = description, display = description }
        end,
      }),
      sorter = telescope_config.generic_sorter({}),
      attach_mappings = function(prompt, map)
        ---@param callback fun(review: pr-review.Review)
        local function close_and(callback)
          return function()
            local entry = action_state.get_selected_entry()
            actions.close(prompt)
            if entry then
              callback(entry.value)
            end
          end
        end
        actions.select_default:replace(close_and(on_open))
        map({ "i", "n" }, "<C-d>", close_and(on_clean))
        return true
      end,
    })
    :find()
end

return M
