# dotfiles

these are my dotfiles, feel free to use/improve them !

## install on a fresh Arch

```sh
sudo pacman -S --needed git
git clone https://github.com/Sebb57/dotfiles ~/dotfiles
~/dotfiles/install.sh             # -n to see what it would do, --help for the options
```

`install.sh` installs the packages (pacman, then pywal, wlogout and spotify from the AUR with yay),
links the configs with `setup.sh`, copies `wallpapers/` to `~/wallpapers`, enables NetworkManager and
bluetooth, starts Hyprland when logging in on tty1 and finishes with `nvim/install.sh`.
Run it as your user; it is safe to run again. Reboot when it is done.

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
~/dotfiles/setup.sh               # hypr waybar nvim rofi dunst wlogout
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
