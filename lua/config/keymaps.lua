local map = vim.keymap.set

map("i", "jk", "<Esc>")

map("n", "<C-h>", "<C-w>h", { desc = "Left window" })
map("n", "<C-j>", "<C-w>j", { desc = "Lower window" })
map("n", "<C-k>", "<C-w>k", { desc = "Upper window" })
map("n", "<C-l>", "<C-w>l", { desc = "Right window" })

map("n", "<S-h>", "<cmd>bprevious<CR>", { desc = "Previous buffer" })
map("n", "<S-l>", "<cmd>bnext<CR>", { desc = "Next buffer" })

map("n", "<leader>w", "<cmd>write<CR>", { desc = "Save" })
-- in a diff opened by a tool, the window of the tool's side (git index version...), not the file's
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
map("n", "<leader>Q", "<cmd>confirm qall<CR>", { desc = "Quit" })
map("n", "<leader>cd", vim.diagnostic.open_float, { desc = "Line diagnostic" })

local function search_selection()
  local lines = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = vim.fn.mode() })
  local escaped = vim.tbl_map(function(l) return vim.fn.escape(l, "\\/") end, lines)
  local pattern = "\\V\\C" .. table.concat(escaped, "\\n")
  -- whole lines only match whole lines
  if vim.fn.mode() == "V" then
    pattern = "^" .. pattern .. "\\m$"
  end
  vim.fn.setreg("/", pattern)
end

map("x", "<leader>r", function()
  search_selection()
  vim.api.nvim_feedkeys(vim.keycode("<Esc>:%s///g<Left><Left>"), "n", false)
end, { desc = "Replace selection in file" })

map("x", "<leader>R", function()
  search_selection()
  vim.cmd("normal! \27")
  local view = vim.fn.winsaveview()
  vim.cmd([[%s//\=join(getreg('0', 1, 1), "\n")/ge]])
  vim.fn.winrestview(view)
end, { desc = "Replace selection in file with last yank" })
