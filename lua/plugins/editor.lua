local function paste_from_register(put)
  local filetype = vim.bo.filetype
  local names, seen = {}, {}
  -- clipboard first, then last yank, deletions and named registers
  for _, name in ipairs(vim.split("+0123456789abcdefghijklmnopqrstuvwxyz-", "")) do
    local text = vim.fn.getreg(name)
    if text:find("%S") and not seen[text] then
      seen[text] = true
      table.insert(names, name)
    end
  end
  local state, actions = require("telescope.actions.state"), require("telescope.actions")
  require("telescope.pickers")
    .new({}, {
      prompt_title = "Paste",
      finder = require("telescope.finders").new_table({
        results = names,
        entry_maker = function(name)
          local text = vim.fn.getreg(name)
          return { value = name, ordinal = text, display = '"' .. name .. "  " .. text:gsub("%s+", " ") }
        end,
      }),
      sorter = require("telescope.config").values.generic_sorter({}),
      previewer = require("telescope.previewers").new_buffer_previewer({
        title = "Content",
        define_preview = function(self, entry)
          vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, vim.fn.getreg(entry.value, 1, 1))
          require("telescope.previewers.utils").highlighter(self.state.bufnr, filetype)
        end,
      }),
      attach_mappings = function(prompt_bufnr)
        actions.select_default:replace(function()
          local entry = state.get_selected_entry()
          actions.close(prompt_bufnr)
          if entry then
            vim.cmd('normal! "' .. entry.value .. put)
          end
        end)
        return true
      end,
    })
    :find()
end

-- the last file parsed, reused while moving between its matches
local parsed = {}

local function is_function(node)
  local type = node:type()
  return (type:find("function") or type:find("method") or type == "func_literal") and not type:find("call")
end

-- the line of the function or method around a line of a file, read from disk
local function enclosing_function(file, lnum)
  local stat = vim.uv.fs_stat(file)
  local lang = vim.treesitter.language.get_lang(vim.filetype.match({ filename = file }) or "")
  -- generated files of several megabytes would take a second to parse on each selection
  if not (stat and stat.size < 1024 * 1024 and lang) then
    return ""
  end
  local version = file .. stat.mtime.sec .. "." .. stat.mtime.nsec
  if parsed.version ~= version then
    local lines = vim.fn.readfile(file)
    local ok, parser = pcall(vim.treesitter.get_string_parser, table.concat(lines, "\n"), lang)
    parsed = { version = version, lines = lines, tree = ok and parser:parse()[1] }
  end
  local lines = parsed.lines
  if not (parsed.tree and lines[lnum]) then
    return ""
  end
  local col = (lines[lnum]:find("%S") or 1) - 1
  local node = parsed.tree:root():named_descendant_for_range(lnum - 1, col, lnum - 1, col)
  while node and not is_function(node) do
    node = node:parent()
  end
  return node and vim.trim(lines[node:start() + 1]) or ""
end

local function with_context(previewer)
  local preview = previewer.preview
  function previewer:preview(entry, status)
    preview(self, entry, status)
    -- the picker can be closed by then
    if not (self.state and vim.api.nvim_win_is_valid(self.state.winid)) then
      return
    end
    local win, winbar = self.state.winid, ""
    -- no selection, or a file entry (find files, recent files): no line to give context to
    local file = entry and entry.lnum and require("telescope.from_entry").path(entry, false, false)
    if file then
      local text = enclosing_function(file, entry.lnum)
      -- cut on the right: the name comes first in a long signature
      local width = vim.api.nvim_win_get_width(win) - 2
      if vim.fn.strdisplaywidth(text) > width then
        text = vim.fn.strcharpart(text, 0, width - 1) .. "…"
      end
      winbar = " " .. text:gsub("%%", "%%%%")
    end
    -- the picker finishes setting up its windows after the first preview
    vim.schedule(function()
      if vim.api.nvim_win_is_valid(win) then
        vim.wo[win].winbar = winbar
      end
    end)
  end
  return previewer
end

-- Test files and test doubles, by naming convention
local test_files = {
  "_test%.go$",
  "_mock%.go$",
  "%.test%.[cm]?[jt]sx?$",
  "%.spec%.[cm]?[jt]sx?$",
  "_spec%.lua$",
  "/__tests__/",
  "/tests?/",
  "/e2e/",
  "/mocks/",
}
local tests_hidden = " · test files hidden"

local function toggle_tests(picker_name)
  return function(prompt_bufnr, map)
    map({ "i", "n" }, "<C-s>", function()
      local state = require("telescope.actions.state")
      local picker = state.get_current_picker(prompt_bufnr)
      local title, hidden = picker.prompt_title:gsub(vim.pesc(tests_hidden), "")
      local line = state.get_current_line()
      -- the replaced search stays out of the previous-searches list
      if type(picker.cache_picker) == "table" then
        picker.cache_picker.disabled = true
      end
      require("telescope.actions").close(prompt_bufnr)
      require("telescope.builtin")[picker_name]({
        default_text = line,
        prompt_title = hidden == 0 and title .. tests_hidden or title,
        file_ignore_patterns = hidden == 0 and test_files or nil,
        jump_type = "never",
      })
    end, { desc = "Show or hide test files" })
    return true
  end
end

return {
  {
    "stevearc/oil.nvim",
    lazy = false,
    opts = {
      watch_for_changes = true,
      view_options = { show_hidden = true },
      keymaps = { q = { "actions.close", mode = "n" } },
    },
    keys = { { "-", "<cmd>Oil<CR>", desc = "Parent directory" } },
  },
  {
    "nvim-tree/nvim-tree.lua",
    keys = { { "<leader>e", "<cmd>NvimTreeFindFileToggle<CR>", desc = "File tree" } },
    opts = {
      hijack_netrw = false,
      hijack_directories = { enable = false },
      update_focused_file = { enable = true },
      view = { width = 35 },
      renderer = { highlight_git = "name" },
    },
  },
  {
    "nvim-telescope/telescope.nvim",
    cmd = "Telescope",
    dependencies = {
      "nvim-lua/plenary.nvim",
      { "nvim-telescope/telescope-fzf-native.nvim", build = "make" },
    },
    keys = {
      { "<leader><leader>", "<cmd>Telescope find_files<CR>", desc = "Files" },
      { "<leader>fw", "<cmd>Telescope grep_string<CR>", desc = "Word under cursor" },
      { "<leader>fb", "<cmd>Telescope buffers<CR>", desc = "Open buffers" },
      { "<leader>fo", "<cmd>Telescope oldfiles<CR>", desc = "Recent files" },
      {
        "<leader>fc",
        function()
          if not vim.fs.root(vim.fn.getcwd(), ".git") then
            return vim.notify("Not a git repository")
          end
          require("telescope.builtin").git_status()
        end,
        desc = "Changed files",
      },
      { "<leader>fd", "<cmd>Telescope diagnostics<CR>", desc = "Diagnostics" },
      { "<leader>fh", "<cmd>Telescope help_tags<CR>", desc = "Help" },
      { "<leader>fk", "<cmd>Telescope keymaps<CR>", desc = "Keymaps" },
      { "<leader>fp", "<cmd>Telescope pickers<CR>", desc = "Previous searches" },
      { "<leader>p", function() paste_from_register("p") end, desc = "Paste from history after" },
      { "<leader>P", function() paste_from_register("P") end, desc = "Paste from history before" },
    },
    config = function()
      local actions = require("telescope.actions")
      require("telescope").setup({
        defaults = {
          cache_picker = { num_pickers = 20, ignore_empty_prompt = true },
          grep_previewer = function(opts) return with_context(require("telescope.previewers").vim_buffer_vimgrep.new(opts)) end,
          qflist_previewer = function(opts) return with_context(require("telescope.previewers").vim_buffer_qflist.new(opts)) end,
          layout_strategy = "vertical",
          layout_config = {
            vertical = { width = 0.95, height = 0.95, preview_height = 0.6 },
          },
          mappings = {
            i = {
              ["<C-Up>"] = actions.cycle_history_prev,
              ["<C-Down>"] = actions.cycle_history_next,
            },
          },
        },
        pickers = {
          lsp_references = { attach_mappings = toggle_tests("lsp_references") },
          lsp_implementations = { attach_mappings = toggle_tests("lsp_implementations") },
          lsp_dynamic_workspace_symbols = { attach_mappings = toggle_tests("lsp_dynamic_workspace_symbols") },
        },
      })
      require("telescope").load_extension("fzf")
    end,
  },
}
