-- mapleader
vim.g.mapleader = " "
-- <LocalLeader> is used by filetype plugins (lean.nvim: ,i infoview ,r restart file ...)
vim.g.maplocalleader = ","

-- INDENTS
vim.opt.smartindent = true
vim.opt.tabstop = 4
vim.opt.softtabstop = 4
vim.opt.shiftwidth = 4
vim.opt.expandtab = true
vim.opt.wrap = false

-- line numbers
vim.opt.relativenumber = false
vim.opt.number = true
vim.opt.signcolumn = "yes"
vim.opt.completeopt = { "menu", "menuone", "noselect" }
vim.opt.pumheight = 12

vim.api.nvim_create_autocmd("BufWritePre", {
  pattern = "*",
  callback = function()
    if vim.fn.expand("%") == "" then
      local fname = vim.fn.input("Enter filename: ")
      if fname ~= "" then
        vim.cmd("saveas " .. fname)
      else
        print("Save cancelled")
        return
      end
    end
  end
})

--clipboard
-- WSL: use the Windows clipboard. win32yank.exe (installed by install.sh) is fast and keeps
-- accents intact; clip.exe/powershell.exe exist on every Windows but are slower and clip.exe
-- mangles non-ASCII text
if vim.fn.executable("win32yank.exe") == 1 then
  vim.g.clipboard = {
    name = "win32yank",
    copy = { ["+"] = "win32yank.exe -i --crlf", ["*"] = "win32yank.exe -i --crlf" },
    paste = { ["+"] = "win32yank.exe -o --lf", ["*"] = "win32yank.exe -o --lf" },
    cache_enabled = 0,
  }
elseif vim.fn.executable("clip.exe") == 1 and vim.fn.executable("powershell.exe") == 1 then
  -- :help clipboard-wsl
  local paste =
    'powershell.exe -NoLogo -NoProfile -c [Console]::Out.Write($(Get-Clipboard -Raw).tostring().replace("`r", ""))'
  vim.g.clipboard = {
    name = "WslClipboard",
    copy = { ["+"] = "clip.exe", ["*"] = "clip.exe" },
    paste = { ["+"] = paste, ["*"] = paste },
    cache_enabled = 0,
  }
end
vim.opt.clipboard:append("unnamedplus")

-- compose files are plain `yaml` by default, which never starts
-- docker_compose_language_service (yamlls still attaches: it knows this filetype)
vim.filetype.add({
  filename = {
    ["docker-compose.yml"] = "yaml.docker-compose",
    ["docker-compose.yaml"] = "yaml.docker-compose",
    ["compose.yml"] = "yaml.docker-compose",
    ["compose.yaml"] = "yaml.docker-compose",
  },
  pattern = {
    [".*/docker%-compose%.[%w_-]+%.ya?ml"] = "yaml.docker-compose",
    [".*/compose%.[%w_-]+%.ya?ml"] = "yaml.docker-compose",
  },
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = {
    "javascript",
    "javascriptreact",
    "typescript",
    "typescriptreact",
    "json",
    "jsonc",
    "css",
    "html",
    "markdown",
  },
  callback = function()
    vim.opt_local.tabstop = 2
    vim.opt_local.softtabstop = 2
    vim.opt_local.shiftwidth = 2
    vim.opt_local.expandtab = true
  end,
})


--start LSP
-- vim.api.nvim_create_autocmd({"BufReadPost", "BufNewFile"}, {
--   callback = function(args)
--     local clients = vim.lsp.get_clients({ bufnr = args.buf })
--     if #clients == 0 then
--       vim.cmd("LspStart")
--     end
--   end,
-- })

-- EPITECH HEADERS
-- no `syntax on` here: nvim enables it by itself after init.lua, and running it this early
-- makes the runtime ftplugins (lua, markdown, ...) read the file given on the command line
-- before lazy.nvim exists, so BufReadPre never loads the LSP/formatter plugins for it
vim.cmd([[
set autoindent
set expandtab
set softtabstop=4
set shiftwidth=4
set shiftround
set smartindent

function! InsertHeaderCE()
    let l:filename = expand("%:t")
    let l:dirname = fnamemodify(getcwd(), ':t') " Get current directory name
    let l:header = [
                \ '/*',
                \ '** EPITECH PROJECT, 2026',
                \ '** ' . l:dirname,
                \ '** File description:',
                \ '** ' . l:filename,
                \ '*/',
                \ ''
                \ ]
    call append(0, l:header)
endfunction

function! InsertHeaderMakefile()
    let l:filename = expand("%:t")
    let l:dirname = fnamemodify(getcwd(), ':t') " Get current directory name
    let l:header = [
                \ '##',
                \ '## EPITECH PROJECT, 2026',
                \ '## ' . l:dirname,
                \ '## File description:',
                \ '## ' . l:filename,
                \ '##',
                \ ''
                \ ]
    call append(0, l:header)
endfunction

function! InsertHeaderPython()
    let l:filename = expand("%:t")
    let l:dirname = fnamemodify(getcwd(), ':t') " Get current directory name
    let l:header = [
                \ '#!/usr/bin/env python3',
                \ '#',
                \ '# EPITECH PROJECT, 2026',
                \ '# ' . l:dirname,
                \ '# File description:',
                \ '# ' . l:filename,
                \ '#',
                \ ''
                \ ]
    call append(0, l:header)
endfunction

function! InsertHeaderHE()
    let l:filename = expand("%:t")
    let l:dirname = fnamemodify(getcwd(), ':t')
    let l:macro_name = substitute(toupper(l:filename), '\.', '_', 'g') . '_'
    let l:header = [
                \ '/*',
                \ '** EPITECH PROJECT, 2026',
                \ '** ' . l:dirname,
                \ '** File description:',
                \ '** ' . l:filename,
                \ '*/',
                \ '',
                \ '#ifndef ' . l:macro_name,
                \ '    #define ' . l:macro_name,
                \ '',
                \ '#endif /* ' . l:macro_name . ' */',
                \ ]
    call append(0, l:header)
endfunction

function! InsertHeaderHaskell()
    let l:filename = expand("%:t")
    let l:dirname = fnamemodify(getcwd(), ':t')
    let l:header = [
                \ '{-',
                \ '-- EPITECH PROJECT, 2026',
                \ '-- ' . l:dirname,
                \ '-- File description:',
                \ '-- ' . l:filename,
                \ '-}'
                \ ]
    call append(0, l:header)
endfunction

function! InsertHeaderH()
    let l:filename = expand('%:t')
    let l:author = 'Seb'
    let l:date = strftime('%Y-%m-%d')
    let l:brief = input('Brief description: ')

    let l:macro_name = substitute(toupper(l:filename), '\.', '_', 'g') . '_'

    let l:header = [
                \ '/**',
                \ ' * @file ' . l:filename,
                \ ' * @brief ' . l:brief,
                \ ' *',
                \ ' * @author ' . l:author,
                \ ' * @date ' . l:date,
                \ '**/',
                \ '',
                \ '#ifndef ' . l:macro_name,
                \ '#define ' . l:macro_name,
                \ '',
                \ '',
                \ '#endif /* ' . l:macro_name . ' */',
                \ ]

    call append(0, l:header)
endfunction

function! InsertHeaderCpp()
    let l:filename = expand('%:t')
    let l:author = 'Seb'
    let l:date = strftime('%Y-%m-%d')
    let l:brief = input('Brief description: ')

    let l:header = [
                \ '/**',
                \ ' * @file ' . l:filename,
                \ ' * @brief ' . l:brief,
                \ ' *',
                \ ' * @author ' . l:author,
                \ ' * @date ' . l:date,
                \ '**/',
                \ '',
                \ ]

    call append(0, l:header)
endfunction

nnoremap <C-p> :call InsertHeaderPython()<CR>

autocmd BufNewFile *.c call InsertHeaderCE()
autocmd BufNewFile *.h call InsertHeaderH()
autocmd BufNewFile *.py call InsertHeaderPython()
autocmd BufNewFile Makefile call InsertHeaderMakefile()
autocmd BufNewFile *.hs call InsertHeaderHaskell()
]])

local header_options = {
    { label = ".h", func = "InsertHeaderH" },
    { label = "cpp", func = "InsertHeaderCpp" },
    { label = ".h (epitech)", func = "InsertHeaderHE" },
    { label = "Makefile", func = "InsertHeaderMakefile" },
    { label = "Python", func = "InsertHeaderPython" },
    { label = "Haskell", func = "InsertHeaderHaskell" },
    { label = "C (epitech)", func = "InsertHeaderCE" },
}

vim.keymap.set("n", "<C-h>", function()
    vim.ui.select(header_options, {
        prompt = "Select header:",
        format_item = function(item)
            return item.label
        end,
    }, function(choice)
        if choice then
            vim.fn[choice.func]()
        end
    end)
end, { noremap = true, silent = true, desc = "Insert Epitech Header" })
