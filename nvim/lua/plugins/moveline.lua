-- moveline is a Rust plugin that is not maintained anymore, building it from scratch fails:
--   * its dependency mlua 0.8 no longer compiles with a recent rustc
--   * it ships no Cargo.lock, and with an old rustc the newest dependencies do not build
-- So: use the lock file kept in this config (build/moveline.Cargo.lock, a known-good set of
-- dependencies) and, when rustup has it, the last toolchain known to work (install.sh
-- installs it). If the build still fails, the same keys fall back to the builtin :move.
local TOOLCHAIN = "1.83.0"
local lockfile = vim.fn.stdpath("config") .. "/build/moveline.Cargo.lock"
local build = ([[sh -c 'cp "%s" Cargo.lock; if rustup toolchain list 2>/dev/null | grep -q "^%s"; then export RUSTUP_TOOLCHAIN=%s; fi; exec make']])
  :format(lockfile, (TOOLCHAIN:gsub("%.", "\\.")), TOOLCHAIN)

return {
  'willothy/moveline.nvim',
  build = build,
  lazy = false,
  config = function()
    local ok, moveline = pcall(require, 'moveline')
    if ok then
      vim.keymap.set('n', '<a-Up>', moveline.up)
      vim.keymap.set('n', '<a-Down>', moveline.down)
      vim.keymap.set('v', '<a-Up>', moveline.block_up)
      vim.keymap.set('v', '<a-Down>', moveline.block_down)
    else
      -- not built (no cargo, build error...)
      vim.keymap.set('n', '<a-Up>', '<cmd>move .-2<cr>==', { silent = true })
      vim.keymap.set('n', '<a-Down>', '<cmd>move .+1<cr>==', { silent = true })
      vim.keymap.set('v', '<a-Up>', ":move '<-2<cr>gv=gv", { silent = true })
      vim.keymap.set('v', '<a-Down>', ":move '>+1<cr>gv=gv", { silent = true })
    end
  end
}
