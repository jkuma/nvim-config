local map = vim.keymap.set

map("i", "jk", "<Esc>")

map("n", "<C-h>", "<C-w>h", { desc = "Left window" })
map("n", "<C-j>", "<C-w>j", { desc = "Lower window" })
map("n", "<C-k>", "<C-w>k", { desc = "Upper window" })
map("n", "<C-l>", "<C-w>l", { desc = "Right window" })
-- Escape clears multiple cursors, Ctrl-l being taken by the window moves
local multicursor = vim.api.nvim_create_namespace("nvim.multicursor")
map("n", "<Esc>", function() vim.api.nvim_buf_clear_namespace(0, multicursor, 0, -1) end, { desc = "Clear cursors" })

map("n", "<S-h>", "<cmd>bprevious<CR>", { desc = "Previous buffer" })
map("n", "<S-l>", "<cmd>bnext<CR>", { desc = "Next buffer" })

map("n", "<leader>w", "<cmd>write<CR>", { desc = "Save" })
-- in a diff opened by a tool, the window of the tool's side (an earlier version...), not the file's
local function diff_tool_window()
  return vim.wo.diff and vim.iter(vim.api.nvim_tabpage_list_wins(0)):find(function(win)
    return vim.wo[win].diff and vim.bo[vim.api.nvim_win_get_buf(win)].buftype ~= ""
  end)
end

-- closes the current file's tab and keeps the window layout; tool windows close with q
map("n", "<leader>q", function()
  if vim.bo.buftype == "" and not diff_tool_window() then
    require("mini.bufremove").delete()
  end
end, { desc = "Close buffer" })
-- q closes a diff opened by a tool, like the other tool windows; elsewhere it records macros
map("n", "q", function()
  local win = diff_tool_window()
  if not win then
    return "q"
  end
  -- a window cannot be closed while the mapping is evaluated
  vim.schedule(function() vim.api.nvim_win_close(win, false) end)
  return ""
end, { expr = true })
map("n", "<leader>Q", "<cmd>qall<CR>", { desc = "Quit" })
map("n", "<leader>u", function()
  vim.cmd.packadd("nvim.undotree")
  vim.cmd.Undotree()
end, { desc = "Undo tree" })

local function search_selection()
  local lines = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = vim.fn.mode() })
  local escaped = vim.tbl_map(function(l) return vim.fn.escape(l, "\\/") end, lines)
  local pattern = "\\V\\C" .. table.concat(escaped, "\\n")
  -- whole lines only match whole lines
  if vim.fn.mode() == "V" then
    pattern = "^" .. pattern .. "\\m$"
  end
  vim.fn.setreg("/", pattern)
  vim.cmd("normal! \27")
end

-- the new text is taken as is, line breaks included
local function replace_selection(text)
  local view = vim.fn.winsaveview()
  vim.g.replacement = text
  vim.cmd([[%s//\=g:replacement/ge]])
  vim.g.replacement = nil
  vim.fn.winrestview(view)
end

map("x", "<leader>r", function()
  search_selection()
  vim.ui.input({ prompt = "Replace with: " }, function(text)
    if text then
      replace_selection((text:gsub("\r", "\n")))
    end
  end)
end, { desc = "Replace selection in file" })

map("x", "<leader>R", function()
  search_selection()
  replace_selection(table.concat(vim.fn.getreg("0", 1, 1), "\n"))
end, { desc = "Replace selection in file with last yank" })
