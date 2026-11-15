return {
  {
    -- Lean 4: language server (`lake serve`, needs elan -> see install.sh), infoview with the
    -- goals, unicode abbreviations (\alpha, \to, \forall ...), :LeanRestartFile, ...
    -- Mappings are on <LocalLeader> (","): ,i infoview  ,r restart file  ,p pause  ,x pin
    "Julian/lean.nvim",
    event = { "BufReadPre *.lean", "BufNewFile *.lean" },
    dependencies = {
      "nvim-telescope/telescope.nvim", -- :Telescope loogle
    },
    init = function()
      ---@type lean.Config
      vim.g.lean_config = { mappings = true }
    end,
    config = function(plugin)
      -- lean.nvim ships vscode-style snippets; the global lazy_load() only sees the plugins
      -- that were on the runtimepath when it ran
      local ok, loader = pcall(require, "luasnip.loaders.from_vscode")
      if ok then
        loader.lazy_load({ paths = { plugin.dir } })
      end

      if vim.fn.executable("lake") == 0 then
        vim.schedule(function()
          vim.notify(
            "Lean: `lake` not found, the language server cannot start.\n"
              .. "Install elan (run install.sh or see https://lean-lang.org/install) and restart nvim.",
            vim.log.levels.WARN
          )
        end)
      end
    end,
  },
}
