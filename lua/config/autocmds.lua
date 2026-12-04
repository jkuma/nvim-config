-- like the other tool windows, help and quickfix close with q
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "help", "qf" },
  callback = function(ev) vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = ev.buf, desc = "Close" }) end,
})

vim.api.nvim_create_autocmd("TextYankPost", {
  callback = function()
    vim.hl.on_yank()
  end,
})

-- files changed on disk show up without leaving Neovim; checked only when idle in Normal mode, not while recording a macro
vim.uv.new_timer():start(1000, 1000, vim.schedule_wrap(function()
  local mode = vim.api.nvim_get_mode()
  if mode.mode == "n" and not mode.blocking and vim.fn.reg_recording() == "" and vim.fn.getcmdwintype() == "" then
    vim.cmd.checktime()
  end
end))

local search_keys = { n = true, N = true, ["*"] = true, ["#"] = true, ["/"] = true, ["?"] = true }

-- search highlights last only while jumping between matches
vim.on_key(function(_, typed)
  if typed == "" or vim.fn.mode() ~= "n" then
    return
  end
  local on = search_keys[vim.fn.keytrans(typed)] or false
  if vim.o.hlsearch ~= on then
    vim.o.hlsearch = on
  end
end, vim.api.nvim_create_namespace("auto_hlsearch"))
