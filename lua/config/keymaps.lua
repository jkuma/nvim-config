local map = vim.keymap.set

map("i", "jk", "<Esc>")

map("n", "<C-h>", "<C-w>h", { desc = "Left window" })
map("n", "<C-j>", "<C-w>j", { desc = "Lower window" })
map("n", "<C-k>", "<C-w>k", { desc = "Upper window" })
map("n", "<C-l>", "<C-w>l", { desc = "Right window" })

map("n", "<S-h>", "<cmd>bprevious<CR>", { desc = "Previous buffer" })
map("n", "<S-l>", "<cmd>bnext<CR>", { desc = "Next buffer" })

map("n", "<leader>w", "<cmd>write<CR>", { desc = "Save" })
-- a file closes its tab and keeps the window layout; a tool window (tree, blame, help...) closes
map("n", "<leader>q", function()
  if vim.bo.buflisted then require("mini.bufremove").delete() else vim.cmd.quit() end
end, { desc = "Close buffer" })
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
