return {
  {
    -- the old `master` branch is frozen and breaks on nvim 0.12
    -- (markdown: "attempt to call method 'range' (a nil value)")
    'nvim-treesitter/nvim-treesitter',
    branch = 'main',
    lazy = false,
    build = ':TSUpdate',
    config = function()
      local ts = require('nvim-treesitter')

      local parsers = {
        "c",
        "cpp",
        "css",
        "dockerfile",
        "html",
        "javascript",
        "json",
        "lua",
        "markdown",
        "markdown_inline",
        "python",
        "rust",
        "tsx",
        "typescript",
        "vim",
        "vimdoc",
        "query",
        "regex",
        "yaml",
        "toml",
        "bash",
        "go",
        "graphql",
        "haskell",
        "make",
        "svelte",
      }
      -- Lean has no parser in nvim-treesitter: lean.nvim brings its own syntax + semantic tokens

      vim.g.treesitter_parsers = parsers -- read by core/bootstrap.lua (install.sh)
      ts.install(parsers)

      local function start(buf, lang)
        if not vim.api.nvim_buf_is_valid(buf) or not pcall(vim.treesitter.start, buf, lang) then
          return
        end
        if vim.treesitter.query.get(lang, 'indents') then
          vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
        end
      end

      -- highlight + indent for every filetype, installing missing parsers on the fly
      vim.api.nvim_create_autocmd('FileType', {
        group = vim.api.nvim_create_augroup('treesitter_start', { clear = true }),
        callback = function(args)
          local buf, lang = args.buf, vim.treesitter.language.get_lang(args.match)
          if not lang then
            return
          end
          if vim.treesitter.language.add(lang) then
            start(buf, lang)
          elseif vim.list_contains(ts.get_available(), lang) then
            ts.install(lang):await(function(err)
              if not err then
                vim.schedule(function() start(buf, lang) end)
              end
            end)
          end
        end,
      })
    end,
  },

  {
    "windwp/nvim-ts-autotag",
    event = "InsertEnter",
    config = function()
      require("nvim-ts-autotag").setup()
    end,
  },

  {
    'numToStr/Comment.nvim',
    config = function()
      local api = require("Comment.api")

      require('Comment').setup()

      -- Toggle comment
      vim.keymap.set("n", "<leader>c", api.toggle.linewise.current, { desc = "Toggle comment line" })
      vim.keymap.set("v", "<leader>c", function()
        local esc = vim.api.nvim_replace_termcodes('<ESC>', true, false, true)
        vim.api.nvim_feedkeys(esc, 'nx', false)
        api.toggle.linewise(vim.fn.visualmode())
      end, { desc = "Toggle comment selection" })

      -- Uncomment explicitly
      vim.keymap.set("n", "<leader>cc", api.uncomment.linewise.current, { desc = "Uncomment line" })
      vim.keymap.set("v", "<leader>cc", function()
        local esc = vim.api.nvim_replace_termcodes('<ESC>', true, false, true)
        vim.api.nvim_feedkeys(esc, 'nx', false)
        api.uncomment.linewise(vim.fn.visualmode())
      end, { desc = "Uncomment selection" })
    end,
  },
}
