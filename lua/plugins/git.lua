-- tig in a float, run from a folder of the repository
local function tig(args, dir)
  if not vim.fs.root(dir, ".git") then
    return vim.notify("Not a git repository")
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local width, height = math.floor(vim.o.columns * 0.95), math.floor(vim.o.lines * 0.95)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
  })
  vim.fn.jobstart(vim.list_extend({ "tig" }, args), {
    term = true,
    cwd = dir,
    on_exit = function()
      vim.schedule(function() pcall(vim.api.nvim_win_close, win, true) end)
    end,
  })
  vim.cmd.startinsert()
end

-- the folder of the current file, or the working directory
local function current_dir()
  local file = vim.api.nvim_buf_get_name(0)
  return vim.bo.buftype == "" and file ~= "" and vim.fs.dirname(file) or vim.fn.getcwd()
end

local function tig_show_line(bufnr, lnum)
  local file = vim.api.nvim_buf_get_name(bufnr)
  local dir = vim.fs.dirname(file)
  -- the buffer as it would be saved, line endings included, so that unchanged lines match the commit
  local bo = vim.bo[bufnr]
  local eol = bo.fileformat == "dos" and "\r\n" or "\n"
  local contents = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), eol)
    .. ((bo.eol or bo.fixeol) and eol or "")
  local out = vim.fn.systemlist(
    { "git", "-C", dir, "blame", "--porcelain", "-L", lnum .. "," .. lnum, "--contents", "-", "--", file },
    contents
  )
  local sha = vim.v.shell_error == 0 and out[1] and out[1]:match("^%x+")
  if not sha or sha:match("^0+$") then
    return vim.notify("This line is not committed yet")
  end
  tig({ "show", sha }, dir)
end

return {
  "lewis6991/gitsigns.nvim",
  -- signs from the start, not only once a key below is used
  lazy = false,
  keys = {
    { "<leader>gq", function() require("gitsigns").setqflist("all") end, desc = "Changes of the repository" },
    { "<leader>gg", function() tig({ "status" }, current_dir()) end, desc = "Repository status in tig" },
  },
  init = function()
    vim.api.nvim_create_autocmd("FileType", {
      pattern = "gitsigns-blame",
      callback = function(ev)
        vim.keymap.set("n", "t", function()
          -- the blamed file sits right of the blame column, line for line
          local source = vim.api.nvim_win_get_buf(vim.fn.win_getid(vim.fn.winnr("l")))
          tig_show_line(source, vim.fn.line("."))
        end, { buffer = ev.buf, nowait = true, desc = "Open commit in tig" })
        vim.keymap.set("n", "q", "<cmd>quit<CR>", { buffer = ev.buf, nowait = true, desc = "Close blame" })
      end,
    })
  end,
  opts = {
    -- new files are changes too
    attach_to_untracked = true,
    on_attach = function(buf)
      local gs = require("gitsigns")
      local map = function(lhs, rhs, desc)
        vim.keymap.set("n", lhs, rhs, { buffer = buf, desc = desc })
      end
      map("]h", function() gs.nav_hunk("next") end, "Next hunk")
      map("[h", function() gs.nav_hunk("prev") end, "Previous hunk")
      map("<leader>gp", gs.preview_hunk, "Preview hunk")
      map("<leader>gi", gs.preview_hunk_inline, "Preview hunk inline")
      map("<leader>gs", gs.stage_hunk, "Stage hunk")
      map("<leader>gr", gs.reset_hunk, "Reset hunk")
      local function lines() return { vim.fn.line("."), vim.fn.line("v") } end
      vim.keymap.set("x", "<leader>gs", function() gs.stage_hunk(lines()) end, { buffer = buf, desc = "Stage lines" })
      vim.keymap.set("x", "<leader>gr", function() gs.reset_hunk(lines()) end, { buffer = buf, desc = "Reset lines" })
      vim.keymap.set({ "o", "x" }, "ih", gs.select_hunk, { buffer = buf, desc = "Hunk" })
      map("<leader>gb", gs.blame, "Blame file")
      map("<leader>gB", gs.blame_line, "Blame line")
      map("<leader>gd", gs.diffthis, "Diff file")
      map("<leader>gt", function() tig_show_line(buf, vim.fn.line(".")) end, "Line commit in tig")
      local function history() tig({ "--follow", "--", vim.api.nvim_buf_get_name(buf) }, current_dir()) end
      map("<leader>gl", history, "File history in tig")
    end,
  },
}
