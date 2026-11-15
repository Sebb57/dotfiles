# dotfiles

these are my dotfiles, feel free to use/improve them !

## nvim (`wsl` branch)

This branch is the Neovim config adapted to Ubuntu under WSL: same config as `main`, with the
Windows clipboard (win32yank) and an install script for Ubuntu.

`nvim/install.sh` installs everything the config needs, links it to `~/.config/nvim` and
provisions plugins, treesitter parsers and language servers:

```sh
git clone -b wsl https://github.com/Sebb57/dotfiles ~/dotfiles
~/dotfiles/nvim/install.sh        # --help for the options
```

Clone it inside WSL (`~/...`), not on the Windows drive (`/mnt/c/...`). For the icons, install a
Nerd Font on Windows and select it in Windows Terminal.
