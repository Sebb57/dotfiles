local M = {}

-- true when a language server can rename the symbol under the cursor
local function lsp_can_rename()
  local buf = vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()

  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, method = "textDocument/rename" })) do
    -- servers without prepareRename give no way to ask first: let them try
    if not client:supports_method("textDocument/prepareRename", buf) then
      return true
    end
    local params = vim.lsp.util.make_position_params(win, client.offset_encoding)
    local res = client:request_sync("textDocument/prepareRename", params, 500, buf)
    if res and res.result then
      return true
    end
  end
  return false
end

function M.refactor()
  if lsp_can_rename() then
    vim.lsp.buf.rename()
    return
  end

  -- no server (or not a symbol): plain text substitution in the buffer
  local word = vim.fn.expand("<cword>")
  if word == "" then
    return
  end
  local new = vim.fn.input("Rename '" .. word .. "' to: ")
  if new ~= "" then
    vim.cmd(("%%s/\\V%s/%s/gc"):format(vim.fn.escape(word, "/\\"), vim.fn.escape(new, "/\\&~")))
  end
end

return M
