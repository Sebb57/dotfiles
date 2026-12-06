local MAX_LEN = 8 -- 8! = 40320 lines; use :Perm! to go past it

local function next_perm(t)
  local i = #t - 1
  while i >= 1 and t[i] >= t[i + 1] do i = i - 1 end
  if i < 1 then return false end
  local j = #t
  while t[j] <= t[i] do j = j - 1 end
  t[i], t[j] = t[j], t[i]
  local l, r = i + 1, #t
  while l < r do
    t[l], t[r] = t[r], t[l]
    l, r = l + 1, r - 1
  end
  return true
end

local function permutations(str)
  local chars = vim.fn.split(str, "\\zs") -- UTF-8 aware
  table.sort(chars)
  local out = { table.concat(chars) }
  while next_perm(chars) do
    out[#out + 1] = table.concat(chars)
  end
  return out
end

local function selection()
  local lines = vim.fn.getregion(vim.fn.getpos("'<"), vim.fn.getpos("'>"), { type = vim.fn.visualmode() })
  return table.concat(lines)
end

vim.api.nvim_create_user_command("Perm", function(opts)
  local str = opts.args ~= "" and opts.args or (opts.range > 0 and selection() or vim.fn.expand("<cword>"))
  str = vim.trim(str)
  if str == "" then
    return vim.notify("Perm: nothing to permute", vim.log.levels.WARN)
  end

  local len = vim.fn.strchars(str)
  if len > MAX_LEN and not opts.bang then
    return vim.notify(("Perm: %d chars is up to %d! lines, use :Perm! to force"):format(len, len), vim.log.levels.WARN)
  end

  local perms = permutations(str)
  vim.cmd("botright new")
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, perms)
  vim.api.nvim_buf_set_name(buf, ("perm://%s (%d)"):format(str, #perms))
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, nowait = true })
end, { nargs = "?", range = true, bang = true, desc = "List all permutations of a string" })

-- Let lowercase :perm / :'<,'>perm work too
vim.cmd([[
  cnoreabbrev <expr> perm (getcmdtype() == ':' && getcmdline() =~# '^\%(''<,''>\)\=perm$') ? 'Perm' : 'perm'
]])
