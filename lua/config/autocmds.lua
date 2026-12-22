-- like the other tool windows, help and quickfix close with q
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "help", "qf", "nvim-undotree" },
  callback = function(ev) vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = ev.buf, desc = "Close" }) end,
})

vim.api.nvim_create_autocmd("TextYankPost", {
  callback = function() vim.hl.hl_op() end,
})

-- a file changed on disk while its buffer has unsaved changes keeps them: a question here would take the next key
-- typed as its answer
vim.api.nvim_create_autocmd("FileChangedShell", {
  callback = function(ev)
    local name = vim.fn.fnamemodify(ev.file, ":.")
    if vim.v.fcs_reason == "conflict" then
      vim.notify(name .. " changed on disk: your unsaved changes are kept, :e! loads the file", vim.log.levels.WARN)
    elseif vim.v.fcs_reason == "deleted" then
      vim.notify(name .. " was deleted on disk", vim.log.levels.WARN)
    end
  end,
})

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
