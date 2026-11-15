-- Headless provisioning, used by install.sh:
--   nvim --headless "+lua require('core.bootstrap').run()"
-- Installs everything the config asks for (treesitter parsers, mason LSP servers,
-- formatters and debug adapters), waits for it, and exits non-zero on failure.
-- Needed because in headless mode nothing waits for the async installs
-- (and mason-lspconfig skips `ensure_installed` altogether).
local M = {}

local TIMEOUT = 30 * 60 * 1000

local function say(msg)
  io.stdout:write(msg .. "\n")
end

local function treesitter()
  local parsers = vim.g.treesitter_parsers or {}
  say(("==> treesitter: %d parsers"):format(#parsers))
  require("nvim-treesitter").install(parsers):wait(TIMEOUT)

  local installed = require("nvim-treesitter").get_installed()
  local missing = vim.tbl_filter(function(p)
    return not vim.list_contains(installed, p)
  end, parsers)
  return missing
end

-- mason package names wanted by mason-lspconfig and mason-nvim-dap
local function wanted_packages()
  local names = {}

  local lsp_map = require("mason-lspconfig.mappings").get_mason_map().lspconfig_to_package
  for _, server in ipairs(require("mason-lspconfig.settings").current.ensure_installed) do
    names[#names + 1] = lsp_map[server] or server
  end

  local dap_map = require("mason-nvim-dap.mappings.source").nvim_dap_to_package
  for _, adapter in ipairs(require("mason-nvim-dap.settings").current.ensure_installed) do
    names[#names + 1] = dap_map[adapter] or adapter
  end

  return names
end

local function mason()
  local registry = require("mason-registry")
  registry.refresh() -- blocking without a callback

  local pending, failed = {}, {}
  registry:on("package:install:success", function(pkg)
    pending[pkg.name] = nil
    say("    ok      " .. pkg.name)
  end)
  registry:on("package:install:failed", function(pkg)
    pending[pkg.name] = nil
    failed[#failed + 1] = pkg.name
    say("    FAILED  " .. pkg.name)
  end)

  -- formatters / linters (blocks until they are done)
  say("==> mason: tools")
  require("mason-tool-installer").check_install(false, true)

  -- let the installs the plugins scheduled themselves (mason-nvim-dap) start first
  vim.wait(1000, function() return false end)

  local names = wanted_packages()
  say(("==> mason: %d language servers / debug adapters"):format(#names))
  for _, name in ipairs(names) do
    local ok, pkg = pcall(registry.get_package, name)
    if not ok then
      failed[#failed + 1] = name .. " (unknown package)"
    elseif not pkg:is_installed() then
      pending[name] = true
      if not pkg:is_installing() then
        pkg:install()
      end
    end
  end

  vim.wait(TIMEOUT, function() return next(pending) == nil end, 250)
  for name in pairs(pending) do
    failed[#failed + 1] = name .. " (timeout)"
  end
  return failed
end

function M.run()
  local ok, err = xpcall(function()
    require("lazy").load({
      plugins = { "mason.nvim", "nvim-lspconfig", "mason-tool-installer.nvim", "nvim-dap" },
    })

    local missing = treesitter()
    local failed = mason()

    if #missing > 0 then
      say("treesitter parsers not installed: " .. table.concat(missing, ", "))
    end
    if #failed > 0 then
      say("mason packages not installed: " .. table.concat(failed, ", "))
      say("(details: :MasonLog)")
    end
    if #missing > 0 or #failed > 0 then
      error("bootstrap incomplete", 0)
    end
    say("==> all good")
  end, debug.traceback)

  if not ok then
    say(tostring(err))
    vim.cmd("cquit 1")
  end
  vim.cmd("qall!")
end

return M
