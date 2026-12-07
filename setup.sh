#!/usr/bin/env bash
# Link the configs of this repo into ~/.config, so edits in ~/dotfiles apply directly
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
# hypr also uses rofi (launcher, wallpaper picker), dunst (notifications), wlogout,
# alacritty (SUPER + Z) and cava; wallpaper.sh writes the colors of the last two
DEFAULT=(hypr waybar nvim rofi dunst wlogout alacritty cava)
NEEDS=(Hyprland hyprpaper hyprlock waybar kitty alacritty rofi dunst wal cava chafa playerctl brightnessctl jq grim nvim python3)

usage() {
    cat <<EOF
usage: ./setup.sh [-n] [name...]

Links ~/dotfiles/<name> to ~/.config/<name> (default: ${DEFAULT[*]}).
An existing config is moved to <name>.bak.<date> first. Safe to run again.

  -n, --dry-run   show what would be done, change nothing
  -h, --help      this help

Neovim plugins, language servers and fonts: nvim/install.sh
EOF
}

DRY=0
names=()
for arg in "$@"; do
    case "$arg" in
        -n | --dry-run) DRY=1 ;;
        -h | --help) usage; exit 0 ;;
        -*) echo "unknown option: $arg (see --help)" >&2; exit 2 ;;
        *) names+=("${arg%/}") ;;
    esac
done
[ ${#names[@]} -gt 0 ] || names=("${DEFAULT[@]}")

run() {
    if [ "$DRY" -eq 1 ]; then echo "      would run: $*"; else "$@"; fi
}

changed=()
link() {
    local src="$DOTFILES/$1" dst="$CONFIG/$1" backup
    if [ ! -d "$src" ]; then
        echo "skip  $1: not in $DOTFILES" >&2
        return 1
    fi
    if [ "$(readlink -f "$dst" 2>/dev/null || true)" = "$(readlink -f "$src")" ]; then
        echo "ok    $dst"
        return 0
    fi
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        backup="$dst.bak.$(date +%Y%m%d-%H%M%S)"
        echo "move  $dst -> $backup"
        run mv "$dst" "$backup"
    fi
    echo "link  $dst -> $src"
    run mkdir -p "$CONFIG"
    run ln -s "$src" "$dst"
    changed+=("$1")
}

status=0
for name in "${names[@]}"; do
    link "$name" || status=1
done

# a running Hyprland keeps watching the old files until it reloads
if [ "$DRY" -eq 0 ] && [[ " ${changed[*]} " == *" hypr "* ]] && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hyprctl reload >/dev/null && echo "hyprland reloaded"
fi

missing=()
for cmd in "${NEEDS[@]}"; do
    command -v "$cmd" >/dev/null || missing+=("$cmd")
done
[ ${#missing[@]} -eq 0 ] || echo "missing programs: ${missing[*]}"

exit "$status"
