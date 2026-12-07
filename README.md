# dotfiles

these are my dotfiles, feel free to use/improve them !

## install on Arch

After archinstall (the Hyprland profile or a bare install), as your user, in a terminal or a tty:

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/Sebb57/dotfiles/main/install.sh)
```

It clones the repo to `~/dotfiles`, installs the packages (pacman, then pywal, wlogout and spotify
from the AUR with yay), swaps pulseaudio for pipewire, links the configs with `setup.sh`,
copies `wallpapers/` to `~/wallpapers`, switches the network to NetworkManager, enables bluetooth,
starts Hyprland on tty1 when there is no display manager, runs `nvim/install.sh`, then offers to reboot.
Safe to run again (`~/dotfiles/install.sh`); `--help` for the options, `-n` for a dry run,
the log is in `~/.cache/dotfiles-install.log`.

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
`setup.sh` links the folders into `~/.config` so edits here apply directly
(existing configs are moved to `<name>.bak.<date>`, safe to run again):

```sh
~/dotfiles/setup.sh               # hypr waybar nvim rofi dunst wlogout alacritty cava
~/dotfiles/setup.sh -n hypr       # dry run, only some folders
```

### HUD

Old computer theme matched to the wallpaper: waybar as the light case, the panels as the dark screen.
Small floating panels run in kitty (python stdlib TUIs, in `hypr/hud/`):

| keys | panel |
| --- | --- |
| `SUPER + Escape` | utils: sys monitor, htop, wifi, bluetooth, volume/mic/brightness, calendar, power |
| `SUPER + M` | now playing (album art, progress, controls) with the real `cava` below |
| `SUPER + CTRL + space / ← / → / ↑ / ↓` | play-pause / previous / next / player volume |

The same shortcut closes the panel; everything inside is driven from the keyboard
(`↑↓` / `jk`, `↵`, `esc`). Clicking a waybar block opens the matching page.

Where to tweak:

- colors: `hypr/palette.css` (used by waybar, the panels, their kitty colors and borders) and `rofi/colors.rasi`.
  It is regenerated from the wallpaper (pywal) by `hypr/Scripts/palette.py` on each
  wallpaper change (`SUPER + Return`), with contrast checks so text stays readable.
- bar size: `height` / margins in `waybar/config.jsonc`, `font-size` at the top of `waybar/style.css`
- panel sizes: `SIZES` at the top of `hypr/conf/hud.lua`, text size in `hypr/hud/kitty.conf`

Needs `kitty`, `python3`, `playerctl`, `cava`, `chafa`, `htop`, `networkmanager`, `bluez-utils`.
