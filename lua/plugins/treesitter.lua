return {
  "nvim-treesitter/nvim-treesitter",
  branch = "main",
  lazy = false,
  build = ":TSUpdate",
  config = function()
    require("nvim-treesitter").install({
      "go", "gomod", "gosum", "gowork",
      "rust", "toml",
      "typescript", "tsx", "javascript", "jsdoc", "json", "html", "css",
      "lua", "luadoc", "vim", "vimdoc", "query",
      "markdown", "markdown_inline", "bash", "yaml", "helm", "gotmpl", "diff", "regex",
      "proto", "graphql", "sql", "dockerfile", "make", "starlark",
    })

    -- folds follow the syntax in file windows, outside of diffs, which fold on their own
    local function fold(win, buf)
      local stat = vim.uv.fs_stat(vim.api.nvim_buf_get_name(buf))
      if vim.bo[buf].buftype == "" and not vim.wo[win].diff and not (stat and stat.size >= vim.g.large_file) then
        vim.wo[win][0].foldmethod = "expr"
        vim.wo[win][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
      end
    end

    vim.api.nvim_create_autocmd("FileType", {
      callback = function(ev)
        if not pcall(vim.treesitter.start, ev.buf) then
          return
        end
        -- without indent rules for the language, the built-in indent is kept
        if vim.treesitter.query.get(vim.treesitter.language.get_lang(ev.match) or ev.match, "indents") then
          vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
        end
        for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
          fold(win, ev.buf)
        end
      end,
    })
    -- a buffer loaded in the background gets its folds once shown
    vim.api.nvim_create_autocmd("BufWinEnter", {
      callback = function(ev)
        if vim.treesitter.highlighter.active[ev.buf] then
          fold(vim.api.nvim_get_current_win(), ev.buf)
        end
      end,
    })
  end,
}
