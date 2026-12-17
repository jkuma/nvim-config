return {
  {
    "folke/lazydev.nvim",
    ft = "lua",
    opts = {
      library = { { path = "${3rd}/luv/library", words = { "vim%.uv" } } },
    },
  },
  {
    "qvalentin/helm-ls.nvim",
    ft = "helm",
    opts = { conceal_templates = { enabled = false } },
  },
  {
    "mason-org/mason-lspconfig.nvim",
    dependencies = {
      { "mason-org/mason.nvim", opts = { ui = { width = 0.95, height = 0.95 } } },
      "neovim/nvim-lspconfig",
    },
    config = function()
      vim.lsp.config("gopls", {
        settings = {
          gopls = {
            staticcheck = true,
            hints = {
              assignVariableTypes = true,
              compositeLiteralFields = true,
              parameterNames = true,
              rangeVariableTypes = true,
            },
          },
        },
      })

      vim.lsp.config("rust_analyzer", {
        settings = { ["rust-analyzer"] = { check = { command = "clippy" } } },
      })

      vim.lsp.config("vtsls", {
        settings = {
          typescript = {
            inlayHints = {
              parameterNames = { enabled = "literals" },
              variableTypes = { enabled = true },
              functionLikeReturnTypes = { enabled = true },
            },
          },
        },
      })

      vim.lsp.config("helm_ls", { workspace_required = true })

      -- the protos do not follow the lint rules; compile errors still show
      vim.lsp.config("buf_ls", {
        handlers = {
          ["textDocument/publishDiagnostics"] = function(err, result, ctx)
            result.diagnostics = vim.tbl_filter(function(d) return d.source ~= "buf lint" end, result.diagnostics)
            vim.lsp.diagnostic.on_publish_diagnostics(err, result, ctx)
          end,
        },
      })

      vim.lsp.config("graphql", {
        -- the server resolves the schema against its working directory
        cmd = function(dispatchers, config)
          return vim.lsp.rpc.start({ "graphql-lsp", "server", "-m", "stream" }, dispatchers, { cwd = config.root_dir })
        end,
        root_dir = function(bufnr, on_dir)
          on_dir(vim.fs.root(bufnr, "gqlgen.yml"))
        end,
        workspace_required = true,
        -- the code generator's config lists the schema files the same way a GraphQL config does
        settings = { ["graphql-config"] = { load = { rootDir = ".", filepath = "gqlgen.yml" } } },
      })

      require("mason-lspconfig").setup({
        ensure_installed = {
          "gopls", "rust_analyzer", "vtsls", "eslint", "lua_ls", "helm_ls", "graphql", "buf_ls", "gh_actions_ls",
        },
        -- the YAML server only checks Helm templates
        automatic_enable = { exclude = { "yamlls" } },
      })

      vim.api.nvim_create_autocmd("LspAttach", {
        callback = function(ev)
          local tb = require("telescope.builtin")
          local map = function(lhs, rhs, desc, mode)
            vim.keymap.set(mode or "n", lhs, rhs, { buffer = ev.buf, desc = desc })
          end
          map("gd", tb.lsp_definitions, "Definition")
          map("gD", vim.lsp.buf.declaration, "Declaration")
          map("grr", tb.lsp_references, "References")
          map("gri", tb.lsp_implementations, "Implementations")
          map("grt", tb.lsp_type_definitions, "Type definition")
          map("gO", tb.lsp_document_symbols, "Document symbols")
          map("gW", tb.lsp_dynamic_workspace_symbols, "Workspace symbols")
          map("<leader>ca", vim.lsp.buf.code_action, "Code actions", { "n", "x" })
          map("<leader>cr", vim.lsp.buf.rename, "Rename")
          map("<leader>cR", "<cmd>lsp restart<cr>", "Restart language servers")
          map("<leader>th", function()
            local on = vim.lsp.inlay_hint.is_enabled({ bufnr = ev.buf })
            vim.lsp.inlay_hint.enable(not on, { bufnr = ev.buf })
          end, "Inlay hints")
        end,
      })
    end,
  },
  {
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    dependencies = { "mason-org/mason.nvim" },
    opts = { ensure_installed = { "goimports", "prettierd", "stylua", "yaml-language-server" } },
  },
}
