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
    .new({ cache_picker = false }, {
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
        -- a register is not a file: every way of opening the selection pastes it
        for _, select in ipairs({ "select_default", "select_horizontal", "select_vertical", "select_tab" }) do
          actions[select]:replace(function()
            local entry = state.get_selected_entry()
            actions.close(prompt_bufnr)
            -- once the prompt has left Insert mode, which moves the cursor
            if entry then
              vim.schedule(function() vim.cmd('normal! "' .. entry.value .. put) end)
            end
          end)
        end
        return true
      end,
    })
    :find()
end

-- the last file parsed, reused while moving between its matches
local parsed = {}

local function is_function(node)
  local type = node:type()
  return (type:find("function") or type:find("method") or type == "func_literal")
    and not (type:find("call") or type:find("index"))
end

-- the line of the function or method around a line of a file, read from disk
local function enclosing_function(file, lnum)
  local stat = vim.uv.fs_stat(file)
  local lang = vim.treesitter.language.get_lang(vim.filetype.match({ filename = file }) or "")
  -- generated files of several megabytes would take a second to parse on each selection
  if not (stat and stat.size < vim.g.large_file and lang) then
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

local filters = require("config.filters")
local toggle = filters.toggle_hidden
local hide_on_alt_t = { mappings = { i = { ["<M-t>"] = toggle }, n = { ["<M-t>"] = toggle } } }

return {
  {
    "stevearc/oil.nvim",
    lazy = false,
    opts = {
      watch_for_changes = true,
      view_options = { show_hidden = true },
      -- Ctrl-h and Ctrl-l move between windows here too
      keymaps = { q = { "actions.close", mode = "n" }, ["<C-h>"] = false, ["<C-l>"] = false },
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
      { "<leader>fl", "<cmd>Telescope resume<CR>", desc = "Last search" },
      { "<leader>p", function() paste_from_register("p") end, desc = "Paste from history after" },
      { "<leader>P", function() paste_from_register("P") end, desc = "Paste from history before" },
    },
    config = function()
      local actions = require("telescope.actions")
      require("telescope").setup({
        defaults = {
          cache_picker = { num_pickers = 20 },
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
              ["<M-c>"] = filters.cycle_case,
            },
            n = { ["<M-c>"] = filters.cycle_case },
          },
        },
        pickers = {
          find_files = hide_on_alt_t,
          live_grep = hide_on_alt_t,
          grep_string = hide_on_alt_t,
          lsp_references = hide_on_alt_t,
          lsp_implementations = hide_on_alt_t,
          lsp_dynamic_workspace_symbols = hide_on_alt_t,
          -- the previous file comes first
          buffers = { sort_mru = true, ignore_current_buffer = true },
          oldfiles = { only_cwd = true },
        },
      })
      require("telescope").load_extension("fzf")
    end,
  },
}
