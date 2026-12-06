local SAMPLE = 8192
local MAX_SIZE = 16 * 1024 * 1024 -- don't auto-dump files bigger than this

local group = vim.api.nvim_create_augroup("BinaryHex", { clear = true })
local pending = {} -- buffers that must open in hex on their next read

local function looks_binary(path)
  local f = io.open(path, "rb")
  if not f then return false end
  local chunk = f:read(SAMPLE) or ""
  f:close()
  return chunk:find("\0", 1, true) ~= nil
end

local function filter(buf, cmd)
  vim.api.nvim_buf_call(buf, function()
    local view = vim.fn.winsaveview()
    local modified = vim.bo.modified
    local ul = vim.bo.undolevels
    vim.bo.undolevels = -1
    vim.cmd("silent keepjumps keepmarks %!" .. cmd)
    vim.bo.undolevels = ul
    vim.fn.winrestview(view)
    vim.bo.modified = modified
  end)
end

local function write_hex(args)
  local buf = args.buf
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local res = vim.system({ "xxd", "-r" }, { stdin = table.concat(lines, "\n") .. "\n", text = false }):wait()
  if res.code ~= 0 then
    return vim.notify("Bin: xxd -r failed: " .. (res.stderr or ""), vim.log.levels.ERROR)
  end
  local path = vim.fn.fnamemodify(args.match, ":p")
  local f, err = io.open(path, "wb")
  if not f then
    return vim.notify("Bin: " .. err, vim.log.levels.ERROR)
  end
  f:write(res.stdout)
  f:close()
  if path == vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":p") then
    vim.bo[buf].modified = false
  end
  vim.api.nvim_echo({ { ('"%s" %dB written'):format(vim.fn.fnamemodify(path, ":~:."), #res.stdout) } }, false, {})
end

local function to_hex(buf)
  if vim.b[buf].hex then return end
  vim.b[buf].hex_ft = vim.bo[buf].filetype
  filter(buf, "xxd -g1")
  vim.b[buf].hex = true
  vim.bo[buf].filetype = "xxd"
  vim.api.nvim_create_autocmd("BufWriteCmd", { group = group, buffer = buf, callback = write_hex })
end

local function from_hex(buf)
  if not vim.b[buf].hex then return end
  filter(buf, "xxd -r")
  vim.b[buf].hex = false
  vim.bo[buf].filetype = vim.b[buf].hex_ft or ""
  vim.api.nvim_clear_autocmds({ group = group, buffer = buf, event = "BufWriteCmd" })
end

vim.api.nvim_create_autocmd("BufReadPre", {
  group = group,
  callback = function(args)
    if not pending[args.buf] and vim.fn.executable("xxd") == 0 then return end
    local stat = vim.uv.fs_stat(args.file)
    if pending[args.buf] or (stat and stat.type == "file" and stat.size <= MAX_SIZE and looks_binary(args.file)) then
      vim.bo[args.buf].binary = true
      pending[args.buf] = true
    end
  end,
})

vim.api.nvim_create_autocmd("BufReadPost", {
  group = group,
  callback = function(args)
    if pending[args.buf] then
      pending[args.buf] = nil
      vim.b[args.buf].hex = false
      to_hex(args.buf)
    end
  end,
})

vim.api.nvim_create_user_command("Bin", function()
  if vim.fn.executable("xxd") == 0 then
    return vim.notify("Bin: xxd not found", vim.log.levels.ERROR)
  end
  local buf = vim.api.nvim_get_current_buf()
  if vim.b[buf].hex then
    return from_hex(buf)
  end
  local file = vim.api.nvim_buf_get_name(buf)
  if not vim.bo[buf].binary and not vim.bo[buf].modified and vim.uv.fs_stat(file) then
    pending[buf] = true
    vim.cmd("edit ++bin")
  else
    vim.bo[buf].binary = true
    to_hex(buf)
  end
end, { desc = "Toggle hex view of the current buffer" })
