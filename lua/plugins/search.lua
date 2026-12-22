local filters = require("config.filters")
local ns = vim.api.nvim_create_namespace("replace_preview")

local function tree_dir()
  local node = vim.bo.filetype == "NvimTree" and require("nvim-tree.api").tree.get_node_under_cursor()
  if node then
    local path = node.type == "directory" and node.absolute_path or vim.fs.dirname(node.absolute_path)
    return path ~= vim.fn.getcwd() and vim.fn.fnamemodify(path, ":.") or nil
  end
end

local function scope(dir)
  return dir and (" in " .. dir .. "/") or ""
end

local case_flags = { smart_case = "--smart-case", respect_case = "--case-sensitive", ignore_case = "--ignore-case" }

local function live_grep(case, text, dir, hidden)
  require("telescope.builtin").live_grep({
    prompt_title = "Grep" .. scope(dir) .. filters.case_mark(case),
    results_title = filters.results_title(nil, hidden),
    default_text = text,
    search_dirs = dir and { dir },
    additional_args = { case_flags[case] },
    file_ignore_patterns = hidden and filters.hidden_patterns() or nil,
    attach_mappings = function(_, map)
      -- the case is the search's own here, so the search starts again
      map({ "i", "n" }, "<M-c>", function(prompt_bufnr)
        local state = require("telescope.actions.state")
        local line = state.get_current_line()
        local picker = state.get_current_picker(prompt_bufnr)
        -- once the results are filtered (Ctrl-Space), the case is the filter's
        if filters.is_fuzzy(picker) then
          return filters.cycle_case(prompt_bufnr)
        end
        -- the replaced search stays out of the previous-searches list
        if type(picker.cache_picker) == "table" then
          picker.cache_picker.disabled = true
        end
        require("telescope.actions").close(prompt_bufnr)
        local still_hidden = filters.is_hidden(picker)
        vim.schedule(function() live_grep(filters.next_case(case), line, dir, still_hidden) end)
      end, { desc = "Cycle case sensitivity" })
      return true
    end,
  })
end

local function replace_in(line, search, replacement)
  return (line:gsub(vim.pesc(search), (replacement:gsub("%%", "%%%%"))))
end

local function file_lines(file)
  if vim.fn.bufloaded(file) == 1 then
    return vim.api.nvim_buf_get_lines(vim.fn.bufnr(file), 0, -1, false)
  end
  return vim.fn.readfile(file)
end

local function save_modified_files()
  local unsaved = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].modified and vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= "" then
      -- a read-only buffer would ask whether to write it anyway
      if vim.bo[buf].readonly or not pcall(vim.api.nvim_buf_call, buf, function() vim.cmd("silent update") end) then
        table.insert(unsaved, vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":."))
      end
    end
  end
  if #unsaved > 0 then
    vim.notify("Could not be saved, searched as on disk: " .. table.concat(unsaved, ", "), vim.log.levels.WARN)
  end
end

local function apply(entries, search, replacement)
  local bufs, lines = {}, 0
  for _, e in ipairs(entries) do
    local buf = vim.fn.bufadd(e.filename)
    vim.fn.bufload(buf)
    local line = vim.api.nvim_buf_get_lines(buf, e.lnum - 1, e.lnum, false)[1]
    if line and line:find(search, 1, true) then
      vim.api.nvim_buf_set_lines(buf, e.lnum - 1, e.lnum, false, { replace_in(line, search, replacement) })
      bufs[buf] = true
      lines = lines + 1
    end
  end
  for buf in pairs(bufs) do
    -- no formatting, so the remaining matches keep their line numbers
    vim.api.nvim_buf_call(buf, function() vim.cmd("silent noautocmd update") end)
  end
  return lines, vim.tbl_count(bufs)
end

local search_step

local function replace_step(search, dir, hidden)
  save_modified_files()
  local entries, seen = {}, {}
  for _, out in ipairs(vim.fn.systemlist({ "rg", "--vimgrep", "--fixed-strings", "--case-sensitive", "--", search, dir })) do
    local file, lnum, text = out:match("^(.-):(%d+):%d+:(.*)$")
    if file and not seen[file .. ":" .. lnum] then
      seen[file .. ":" .. lnum] = true
      table.insert(entries, { filename = file, lnum = tonumber(lnum), text = text })
    end
  end
  -- left out, not just hidden: every listed match gets replaced
  if hidden then
    local patterns = filters.hidden_patterns()
    entries = vim.tbl_filter(function(e) return not filters.is_hideable(e.filename, patterns) end, entries)
  end
  if #entries == 0 then
    return vim.notify('No match for "' .. search .. '"' .. (hidden and " outside test and generated files" or ""))
  end

  local replacement = ""
  local state, actions = require("telescope.actions.state"), require("telescope.actions")
  require("telescope.pickers")
    .new({ cache_picker = false }, {
      prompt_title = 'Replace "' .. search .. '"' .. scope(dir) .. " with",
      results_title = filters.results_title(nil, hidden),
      finder = require("telescope.finders").new_table({
        results = entries,
        entry_maker = function(e)
          return {
            value = e,
            filename = e.filename,
            lnum = e.lnum,
            ordinal = e.filename,
            display = function()
              return e.filename .. ":" .. e.lnum .. ": " .. vim.trim(replace_in(e.text, search, replacement))
            end,
          }
        end,
      }),
      sorter = require("telescope.sorters").empty(),
      -- the prompt is the replacement, not a filter
      on_input_filter_cb = function(prompt)
        replacement = prompt
        return { prompt = "" }
      end,
      previewer = require("telescope.previewers").new_buffer_previewer({
        title = "Preview",
        define_preview = function(self, entry)
          local buf, lnum = self.state.bufnr, entry.lnum
          local lines = file_lines(entry.filename)
          local old = lines[lnum] or ""
          lines[lnum] = replace_in(old, search, replacement)
          vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
          local ft = vim.filetype.match({ filename = entry.filename })
          if ft then
            require("telescope.previewers.utils").highlighter(buf, ft)
          end
          vim.api.nvim_buf_set_extmark(buf, ns, lnum - 1, 0, {
            line_hl_group = "DiffAdd",
            virt_lines = { { { (old:gsub("\t", (" "):rep(vim.bo[buf].tabstop))), "DiffDelete" } } },
            virt_lines_above = true,
          })
          local win = self.state.winid
          -- the window shows the buffer only once the preview is drawn
          vim.schedule(function()
            if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
              vim.api.nvim_win_set_cursor(win, { lnum, 0 })
              vim.api.nvim_win_call(win, function()
                vim.cmd("normal! zz")
                vim.fn.winrestview({ topfill = 1 })
              end)
            end
          end)
        end,
      }),
      attach_mappings = function(prompt_bufnr, map)
        actions.select_default:replace(function()
          local picker = state.get_current_picker(prompt_bufnr)
          picker:delete_selection(function(entry) return apply({ entry.value }, search, replacement) > 0 end)
          if #picker.finder.results == 0 then
            actions.close(prompt_bufnr)
          end
        end)
        map({ "i", "n" }, "<C-a>", function()
          local picker = state.get_current_picker(prompt_bufnr)
          local remaining = vim.tbl_map(function(entry) return entry.value end, picker.finder.results)
          actions.close(prompt_bufnr)
          vim.notify(("%d lines replaced in %d files"):format(apply(remaining, search, replacement)))
        end, { desc = "Replace all" })
        map({ "i", "n" }, "<S-Tab>", function()
          actions.close(prompt_bufnr)
          vim.schedule(function() search_step(search, dir, hidden) end)
        end, { desc = "Back to search" })
        return true
      end,
    })
    :find()
end

search_step = function(text, dir, hidden)
  require("telescope.builtin").live_grep({
    prompt_title = "Search" .. scope(dir) .. ", then Tab to replace",
    results_title = filters.results_title(nil, hidden),
    default_text = text,
    search_dirs = dir and { dir },
    cache_picker = false,
    additional_args = { "--fixed-strings", "--case-sensitive" },
    file_ignore_patterns = hidden and filters.hidden_patterns() or nil,
    attach_mappings = function(prompt_bufnr, map)
      map({ "i", "n" }, "<Tab>", function()
        local state = require("telescope.actions.state")
        local search, still_hidden = state.get_current_line(), filters.is_hidden(state.get_current_picker(prompt_bufnr))
        require("telescope.actions").close(prompt_bufnr)
        if search ~= "" then
          vim.schedule(function() replace_step(search, dir, still_hidden) end)
        end
      end, { desc = "Replace" })
      return true
    end,
  })
end

return {
  "nvim-telescope/telescope.nvim",
  keys = {
    { "<leader>fg", function() live_grep("smart_case", nil, tree_dir()) end, desc = "Grep project" },
    { "<leader>fr", function() search_step(nil, tree_dir()) end, desc = "Search and replace in project" },
    {
      "<leader>fr",
      function()
        local text = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = vim.fn.mode() })[1]
        vim.cmd("normal! \27")
        search_step(text)
      end,
      mode = "x",
      desc = "Search and replace selection in project",
    },
  },
}
