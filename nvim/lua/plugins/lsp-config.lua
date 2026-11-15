return {
  {
    "windwp/nvim-autopairs",
    event = "InsertEnter",
    config = function()
      require("nvim-autopairs").setup({
        check_ts = true,
        ts_config = {
          lua = { "string" },
          javascript = { "template_string" },
          javascriptreact = { "template_string" },
          typescript = { "template_string" },
          typescriptreact = { "template_string" },
        },
        disable_filetype = { "TelescopePrompt", "spectre_panel" },
        fast_wrap = {
          map = "<M-e>",
          chars = { "{", "[", "(", '"', "'" },
          pattern = [=[[%'%"%>%]%)%}%,]]=],
          end_key = "$",
          keys = "qwertyuiopzxcvbnmasdfghjkl",
          check_comma = true,
          highlight = "Search",
          highlight_grey = "Comment"
        },
      })
    end,
  },
  {
    'williamboman/mason.nvim',
    cmd = 'Mason',
    opts = {
      ui = {
        border = 'rounded',
        icons = {
          package_installed = "✓",
          package_pending = "➜",
          package_uninstalled = "✗"
        }
      }
    },
  },
  {
    -- neovim API completion/types in the config (replaces the archived neodev.nvim)
    'folke/lazydev.nvim',
    ft = 'lua',
    opts = {
      library = {
        { path = '${3rd}/luv/library', words = { 'vim%.uv' } },
        { path = 'snacks.nvim', words = { 'Snacks' } },
      },
    },
  },
  -- JSON/YAML schemas (package.json, tsconfig, docker-compose, github workflows...)
  { 'b0o/SchemaStore.nvim', lazy = true, version = false },
  {
    'hrsh7th/nvim-cmp',
    event = { 'InsertEnter', 'CmdlineEnter' },
    dependencies = {
      'hrsh7th/cmp-nvim-lsp',
      'hrsh7th/cmp-buffer',
      'hrsh7th/cmp-path',
      'hrsh7th/cmp-cmdline',
      'hrsh7th/cmp-nvim-lua',
      'SergioRibera/cmp-dotenv',
      'L3MON4D3/LuaSnip',
      'saadparwaiz1/cmp_luasnip',
      'rafamadriz/friendly-snippets',
      'onsails/lspkind.nvim',
    },
    config = function()
      local cmp = require('cmp')
      local luasnip = require('luasnip')
      local lspkind = require('lspkind')
      local ok_autopairs, cmp_autopairs = pcall(require, 'nvim-autopairs.completion.cmp')

      require("luasnip.loaders.from_vscode").lazy_load()

      -- in prose, <CR> must insert a newline unless an item was explicitly picked
      local prose = { markdown = true, text = true, gitcommit = true }

      cmp.setup({
        snippet = {
          expand = function(args)
            luasnip.lsp_expand(args.body)
          end,
        },
        window = {
          completion = cmp.config.window.bordered(),
          documentation = cmp.config.window.bordered(),
        },
        formatting = {
          format = lspkind.cmp_format({
            mode = 'symbol_text',
            maxwidth = 50,
            ellipsis_char = '...',
          })
        },
        mapping = cmp.mapping.preset.insert({
          ['<C-Space>'] = cmp.mapping.complete(),
          ['<C-e>'] = cmp.mapping.abort(),
          ['<CR>'] = cmp.mapping(function(fallback)
            if cmp.visible() and (cmp.get_selected_entry() or not prose[vim.bo.filetype]) then
              cmp.confirm({ select = true })
            else
              fallback()
            end
          end),
          ['<Up>'] = cmp.mapping.select_prev_item(),
          ['<Down>'] = cmp.mapping.select_next_item(),
          ['<Tab>'] = cmp.mapping(function(fallback)
            if cmp.visible() then
              cmp.select_next_item()
            elseif luasnip.expand_or_jumpable() then
              luasnip.expand_or_jump()
            else
              fallback()
            end
          end, { 'i', 's' }),
          ['<S-Tab>'] = cmp.mapping(function(fallback)
            if cmp.visible() then
              cmp.select_prev_item()
            elseif luasnip.jumpable(-1) then
              luasnip.jump(-1)
            else
              fallback()
            end
          end, { 'i', 's' }),
        }),
        sources = cmp.config.sources({
          { name = 'lazydev', group_index = 0 },
          { name = 'nvim_lsp', priority = 1000 },
          { name = 'luasnip', priority = 750 },
          { name = 'nvim_lua', priority = 650 },
          { name = 'path', priority = 500 },
          { name = 'buffer', priority = 250 },
          { name = 'dotenv', priority = 200 },
        }),
        experimental = {
          ghost_text = {
            hl_group = "LspCodeLens",
          },
        },
      })

      -- markdown: marksman (headings, [links](), [[wiki links]]), snippets, file paths,
      -- and words from every open buffer
      cmp.setup.filetype({ 'markdown' }, {
        sources = cmp.config.sources({
          { name = 'nvim_lsp', priority = 1000 },
          { name = 'luasnip', priority = 750 },
          { name = 'path', priority = 500 },
        }, {
          {
            name = 'buffer',
            keyword_length = 3,
            option = {
              get_bufnrs = function()
                return vim.tbl_filter(function(b)
                  return vim.bo[b].buflisted and vim.api.nvim_buf_line_count(b) < 10000
                end, vim.api.nvim_list_bufs())
              end,
            },
          },
        }),
      })

      if ok_autopairs then
        cmp.event:on('confirm_done', cmp_autopairs.on_confirm_done())
      end

      cmp.setup.cmdline({ '/', '?' }, {
        mapping = cmp.mapping.preset.cmdline(),
        sources = {
          { name = 'buffer' }
        }
      })

      cmp.setup.cmdline(':', {
        mapping = cmp.mapping.preset.cmdline(),
        sources = cmp.config.sources({
          { name = 'path' }
        }, {
          { name = 'cmdline' }
        })
      })
    end,
  },
  {
    'neovim/nvim-lspconfig',
    event = { 'BufReadPre', 'BufNewFile' },
    dependencies = {
      'williamboman/mason.nvim',
      'williamboman/mason-lspconfig.nvim',
      'hrsh7th/cmp-nvim-lsp',
      'b0o/SchemaStore.nvim',
    },
    config = function()
      -- every server advertises nvim-cmp's completion capabilities (snippets, resolve, ...)
      vim.lsp.config('*', {
        capabilities = require('cmp_nvim_lsp').default_capabilities(),
      })

      -- Configuration des serveurs LSP (merged on top of nvim-lspconfig's defaults)
      local servers = {
        lua_ls = {
          settings = {
            Lua = {
              completion = { callSnippet = 'Replace' },
              diagnostics = { globals = { 'vim' } },
              workspace = { checkThirdParty = false },
              telemetry = { enable = false },
            },
          },
        },
        pyright = {
          settings = {
            python = {
              analysis = {
                autoSearchPaths = true,
                useLibraryCodeForTypes = true,
                diagnosticMode = 'workspace'
              }
            }
          }
        },
        ts_ls = {
          settings = {
            typescript = {
              inlayHints = {
                includeInlayParameterNameHints = 'all',
                includeInlayParameterNameHintsWhenArgumentMatchesName = false,
                includeInlayFunctionParameterTypeHints = true,
                includeInlayVariableTypeHints = true,
                includeInlayPropertyDeclarationTypeHints = true,
                includeInlayFunctionLikeReturnTypeHints = true,
                includeInlayEnumMemberValueHints = true,
              }
            },
            javascript = {
              inlayHints = {
                includeInlayParameterNameHints = 'all',
                includeInlayParameterNameHintsWhenArgumentMatchesName = false,
                includeInlayFunctionParameterTypeHints = true,
                includeInlayVariableTypeHints = true,
                includeInlayPropertyDeclarationTypeHints = true,
                includeInlayFunctionLikeReturnTypeHints = true,
                includeInlayEnumMemberValueHints = true,
              }
            }
          }
        },
        eslint = {
          settings = {
            workingDirectory = { mode = 'auto' },
          },
        },
        tailwindcss = {
          settings = {
            tailwindCSS = {
              lint = {
                invalidApply = 'error',
              },
            },
          },
        },
        emmet_ls = {
          filetypes = {
            'html',
            'css',
            'scss',
            'sass',
            'less',
            'javascriptreact',
            'typescriptreact',
            'javascript',
            'typescript',
          },
        },
        jsonls = {
          before_init = function(_, config)
            config.settings.json.schemas = require('schemastore').json.schemas()
          end,
          settings = { json = { validate = { enable = true } } },
        },
        yamlls = {
          before_init = function(_, config)
            config.settings.yaml.schemas = require('schemastore').yaml.schemas()
          end,
          settings = {
            yaml = {
              schemaStore = { enable = false, url = '' },
            },
          },
        },
      }

      for name, config in pairs(servers) do
        vim.lsp.config(name, config)
      end

      -- servers that mason does not manage: enabled only when the toolchain provides them
      --   hls -> ghcup install hls   (Lean is handled by lean.nvim, see plugins/lean.lua)
      if vim.fn.executable('haskell-language-server-wrapper') == 1 then
        vim.lsp.enable('hls')
      end

      vim.api.nvim_create_autocmd('LspAttach', {
        group = vim.api.nvim_create_augroup('lsp_attach_keymaps', { clear = true }),
        callback = function(args)
          local opts = { buffer = args.buf, noremap = true, silent = true }
          vim.keymap.set('n', 'gd', vim.lsp.buf.definition, opts)
          vim.keymap.set('n', 'gr', vim.lsp.buf.references, opts)
          vim.keymap.set('n', 'gD', vim.lsp.buf.declaration, opts)
          vim.keymap.set('n', 'gi', vim.lsp.buf.implementation, opts)
          vim.keymap.set('n', 'K', vim.lsp.buf.hover, opts)
          vim.keymap.set({ 'n', 'i' }, '<C-k>', vim.lsp.buf.signature_help, opts)
          vim.keymap.set('n', '<space>D', vim.lsp.buf.type_definition, opts)
          vim.keymap.set('n', '<space>rn', vim.lsp.buf.rename, opts)
          vim.keymap.set('n', '<space>ca', vim.lsp.buf.code_action, opts)
          vim.keymap.set('n', '<space>f', function()
            local ok, conform = pcall(require, 'conform')
            if ok then
              conform.format({ async = true, lsp_format = 'fallback' })
              return
            end

            vim.lsp.buf.format({ async = true })
          end, opts)

          vim.keymap.set('n', '<leader>h', function()
            vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = 0 }), { bufnr = 0 })
          end, opts)

          vim.keymap.set('n', 'gl', vim.diagnostic.open_float, opts)
          vim.keymap.set('n', '[d', function() vim.diagnostic.jump({ count = -1, float = true }) end, opts)
          vim.keymap.set('n', ']d', function() vim.diagnostic.jump({ count = 1, float = true }) end, opts)
          vim.keymap.set('n', '<space>q', vim.diagnostic.setloclist, opts)
        end,
      })

      local signs = { Error = "\u{f057}", Warn = "\u{f071}", Hint = "💡", Info = "\u{f05a}" }
      vim.diagnostic.config({
        virtual_text = true,
        signs = {
          text = {
            [vim.diagnostic.severity.ERROR] = signs.Error,
            [vim.diagnostic.severity.WARN] = signs.Warn,
            [vim.diagnostic.severity.HINT] = signs.Hint,
            [vim.diagnostic.severity.INFO] = signs.Info,
          },
        },
        update_in_insert = false,
        underline = true,
        severity_sort = true,
        float = {
          focusable = false,
          style = 'minimal',
          border = 'rounded',
          source = true,
          header = '',
          prefix = '',
        },
      })

      -- installs these servers and enables every server mason has installed
      require('mason-lspconfig').setup({
        ensure_installed = {
          'lua_ls',
          'clangd',
          'pyright',
          'ts_ls',
          'html',
          'cssls',
          'eslint',
          'tailwindcss',
          'emmet_ls',
          'rust_analyzer',
          'gopls',
          'marksman',
          'jsonls',
          'yamlls',
          'bashls',
          'taplo',
          'dockerls',
          'docker_compose_language_service',
          'svelte',
        },
        automatic_enable = {
          exclude = {
            -- broken mason install (ModuleNotFoundError) and redundant with pyright
            'jedi_language_server',
            -- installed as a formatter for conform: no need for a second client on lua buffers
            'stylua',
          },
        },
      })
    end
  },
--   {
--     'kosayoda/nvim-lightbulb',
--     event = 'BufReadPre',
--     config = function()
--       require('nvim-lightbulb').setup({
--         autocmd = { enabled = true },
--         ignore = {
--           clients = {},
--           filetypes = {},
--         },
--         sign = {
--           enabled = false,
--           priority = 10,
--         },
--         float = {
--           enabled = false,
--           text = "💡",
--           win_opts = {},
--         },
--         virtual_text = {
--           enabled = true,
--           text = "💡",
--           pos = "eol",
--         },
--         status_text = {
--           enabled = false,
--           text = "💡",
--           text_unavailable = ""
--         }
--       })
--     end
--   },
}
