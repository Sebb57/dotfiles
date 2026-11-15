# dotfiles

these are my dotfiles, feel free to use/improve them !

## nvim

`nvim/install.sh` installs everything the Neovim config needs (Arch, Fedora, Debian/Ubuntu),
links it to `~/.config/nvim` and provisions plugins, treesitter parsers and language servers:

```sh
git clone https://github.com/DoussangSebastien/dotfiles ~/dotfiles
~/dotfiles/nvim/install.sh        # --help for the options
```

On Ubuntu under WSL, use the `wsl` branch instead.
