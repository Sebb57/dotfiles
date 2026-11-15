return {
  {
    "stevearc/conform.nvim",
    event = { "BufReadPre", "BufNewFile" },
    config = function()
      local conform = require("conform")

      local formatters_by_ft = {
        javascript = { "prettierd" },
        javascriptreact = { "prettierd" },
        typescript = { "prettierd" },
        typescriptreact = { "prettierd" },
        html = { "prettierd" },
        css = { "prettierd" },
        json = { "prettierd" },
        jsonc = { "prettierd" },
        markdown = { "prettierd" },
        yaml = { "prettierd" },
        lua = { "stylua" },
      }

      conform.setup({
        formatters_by_ft = formatters_by_ft,
        -- only the filetypes above are formatted on save ("yaml.docker-compose" counts as yaml)
        format_on_save = function(bufnr)
          for _, ft in ipairs(vim.split(vim.bo[bufnr].filetype, ".", { plain = true })) do
            if formatters_by_ft[ft] then
              return { lsp_format = "fallback", timeout_ms = 2000 }
            end
          end
          return nil
        end,
      })
    end,
  },

  {
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    dependencies = {
      "williamboman/mason.nvim",
    },
    event = { "BufReadPre", "BufNewFile" },
    config = function()
      require("mason-tool-installer").setup({
        ensure_installed = {
          "prettierd",
          "eslint_d",
          "stylua",
          "shellcheck", -- bashls runs it for its diagnostics
        },
        auto_update = false,
        run_on_start = true,
        start_delay = 3000,
      })

      -- the plugin hooks VimEnter, which is long gone when lazy loads it on BufReadPre
      if vim.v.vim_did_enter == 1 then
        require("mason-tool-installer").run_on_start()
      end
    end,
  },
}
