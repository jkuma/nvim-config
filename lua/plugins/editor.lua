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

return {
  {
    "stevearc/oil.nvim",
    lazy = false,
    opts = { view_options = { show_hidden = true }, keymaps = { q = { "actions.close", mode = "n" } } },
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
      })
      require("telescope").load_extension("fzf")
    end,
  },
}
