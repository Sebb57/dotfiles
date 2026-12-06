# dotfiles

these are my dotfiles, feel free to use/improve them !

## nvim

`nvim/install.sh` installs everything the Neovim config needs (Arch, Fedora, Debian/Ubuntu),
links it to `~/.config/nvim` and provisions plugins, treesitter parsers and language servers:

```sh
git clone https://github.com/Sebb57/dotfiles ~/dotfiles
~/dotfiles/nvim/install.sh        # --help for the options
```

On Ubuntu under WSL, use the `wsl` branch instead.

## hyprland, waybar, rofi, dunst, wlogout

The Hyprland config is in Lua (Hyprland >= 0.57): `hypr/hyprland.lua` loads the modules in `hypr/conf/`.
Link the folders into `~/.config` so edits here apply directly:

```sh
for d in hypr waybar rofi dunst wlogout; do ln -s ~/dotfiles/$d ~/.config/$d; done
```
