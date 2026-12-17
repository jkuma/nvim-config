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
      "proto", "graphql", "sql", "dockerfile", "make",
    })

    vim.api.nvim_create_autocmd("FileType", {
      callback = function(ev)
        if not pcall(vim.treesitter.start, ev.buf) then
          return
        end
        -- without indent rules for the language, the built-in indent is kept
        if vim.treesitter.query.get(vim.treesitter.language.get_lang(ev.match) or ev.match, "indents") then
          vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
        end
      end,
    })
  end,
}
