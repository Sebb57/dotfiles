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

### HUD (branch `experimentation`)

Beige computer theme: waybar as the beige case, the panels as the black screen.
Small floating panels run in kitty (python stdlib TUIs, in `hypr/hud/`):

| keys | panel |
| --- | --- |
| `SUPER + U` | utils: sys monitor, htop, wifi, bluetooth, volume/mic/brightness, calendar, power |
| `SUPER + M` | now playing (album art, progress, controls) with the real `cava` below |
| `SUPER + CTRL + space / ← / → / ↑ / ↓` | play-pause / previous / next / player volume |

The same shortcut closes the panel; everything inside is driven from the keyboard
(`↑↓` / `jk`, `↵`, `esc`). Clicking a waybar block opens the matching page.

Where to tweak:

- colors: `hypr/palette.css` (used by waybar, the panels, their kitty colors and borders)
- bar size: `height` / margins in `waybar/config.jsonc`, `font-size` at the top of `waybar/style.css`
- panel sizes: `SIZES` at the top of `hypr/conf/hud.lua`, text size in `hypr/hud/kitty.conf`

Needs `kitty`, `python3`, `playerctl`, `cava`, `chafa`, `htop`, `networkmanager`, `bluez-utils`.
