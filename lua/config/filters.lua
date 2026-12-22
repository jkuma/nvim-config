-- Filters shared by the search lists: test and generated files, and case
local M = {}

-- test files, test doubles and generated code, by naming convention
local hideable_names = {
  "_test%.go$",
  "_mocks?%.go$",
  "%.test%.[cm]?[jt]sx?$",
  "%.spec%.[cm]?[jt]sx?$",
  "_spec%.lua$",
  "_gen%.go$",
  "%.pb%.go$",
  "%.pb%.gw%.go$",
  "^generated%.go$",
  "/generated%.go$",
}
local hideable_folders = { "__tests__", "__mocks__", "tests?", "e2e", "mocks" }

local cases = { "smart_case", "respect_case", "ignore_case" }
local case_names = { respect_case = "case sensitive", ignore_case = "ignore case" }

-- folders count below the working directory, in absolute and relative paths alike
function M.hidden_patterns()
  local root = vim.pesc(vim.fn.getcwd())
  local patterns = vim.list_extend({}, hideable_names)
  for _, folder in ipairs(hideable_folders) do
    vim.list_extend(patterns, {
      "^" .. root .. "/" .. folder .. "/",
      "^" .. root .. "/.*/" .. folder .. "/",
      "^" .. folder .. "/",
      "^[^/].*/" .. folder .. "/",
    })
  end
  return patterns
end

function M.is_hideable(path, patterns)
  return vim.iter(patterns or M.hidden_patterns()):any(function(pattern) return path:find(pattern) ~= nil end)
end

function M.is_hidden(picker) return picker.file_ignore_patterns ~= nil end

-- only the fuzzy filter has a case setting
function M.is_fuzzy(picker) return picker.sorter.state.slab ~= nil end

function M.next_case(case)
  local index = vim.iter(cases):enumerate():find(function(_, c) return c == case end) or 0
  return cases[index % #cases + 1]
end

function M.case_mark(case) return case_names[case] and " · " .. case_names[case] or "" end

function M.results_title(case, hidden)
  return "Results" .. M.case_mark(case) .. (hidden and " · tests and generated files hidden" or "")
end

-- runs the search again as typed, so that results still coming in are dropped
local function rerun(picker)
  picker.results_title = M.results_title(picker.sorter.case, M.is_hidden(picker))
  picker.layout.results.border:change_title(picker.results_title)
  picker:reset_prompt(require("telescope.actions.state").get_current_line())
end

function M.toggle_hidden(prompt_bufnr)
  local picker = require("telescope.actions.state").get_current_picker(prompt_bufnr)
  picker.file_ignore_patterns = not M.is_hidden(picker) and M.hidden_patterns() or nil
  rerun(picker)
end

function M.cycle_case(prompt_bufnr)
  local picker = require("telescope.actions.state").get_current_picker(prompt_bufnr)
  if not M.is_fuzzy(picker) then
    return vim.notify("This list has no case setting")
  end
  local old = picker.sorter
  local case = M.next_case(old.case or "smart_case")
  local new = require("telescope").extensions.fzf.native_fzf_sorter({ case_mode = case, fuzzy = true })
  new.case = case
  -- the type filter of symbol lists (":function:") goes along
  for _, key in ipairs({ "_delimiter", "tags", "filter_function", "_was_discarded" }) do
    new[key] = rawget(old, key)
  end
  old:_destroy()
  new:_init()
  picker.sorter = new
  rerun(picker)
end

return M
