#!/usr/bin/env bash
#
# Turns a fresh Arch install into this desktop: Hyprland, waybar, rofi, dunst, wlogout,
# the HUD panels, the wallpaper and Neovim.
#
#   sudo pacman -S --needed git
#   git clone https://github.com/Sebb57/dotfiles ~/dotfiles
#   ~/dotfiles/install.sh
#
# Steps:
#   1. system update and packages from the Arch repos
#   2. AUR packages (pywal, wlogout, spotify), with yay built first if there is
#      no AUR helper                                                   --no-aur
#   3. configs linked into ~/.config by setup.sh (an existing config is kept
#      as <name>.bak.<date>)
#   4. wallpapers/ copied to ~/wallpapers, pywal colors generated
#   5. NetworkManager and bluetooth enabled                            --no-services
#   6. Hyprland started when logging in on tty1, unless a display
#      manager is enabled                                              --no-autostart
#   7. Neovim: nvim/install.sh (plugins, language servers...)          --no-nvim
#
# Run it as your user, not as root: sudo asks for the password once.
# Safe to run again: what is already there is left alone.
#
#   -n, --dry-run   show what would be done, change nothing
#   -h, --help      this help

set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WALLPAPERS="$HOME/wallpapers" # where hypr/Scripts/wallpaper.sh (SUPER + Return) looks

PACKAGES=(
    # Hyprland and what hypr/conf starts or binds
    hyprland hyprpaper hyprlock xdg-desktop-portal-hyprland
    waybar rofi dunst libnotify
    kitty alacritty thunar firefox
    # sound, network and bluetooth (waybar blocks, HUD pages)
    pipewire pipewire-pulse wireplumber libpulse pavucontrol
    networkmanager bluez bluez-utils blueman
    # scripts and HUD panels
    python jq playerctl brightnessctl upower cava chafa htop psmisc
    grim slurp wl-clipboard zenity imagemagick
    # fonts: FiraCode Nerd (waybar, HUD), JetBrains Mono (hyprlock), Fira Sans (wlogout)
    ttf-firacode-nerd ttf-jetbrains-mono-nerd ttf-jetbrains-mono ttf-fira-sans
    woff2-font-awesome noto-fonts noto-fonts-emoji
    # to build the AUR packages
    git base-devel
)

AUR_PACKAGES=(
    python-pywal # wal: colors from the wallpaper
    wlogout      # power screen
    spotify      # SUPER + S, the music HUD follows it first
)

DRY=0 AUR=1 SERVICES=1 AUTOSTART=1 NVIM=1
for arg in "$@"; do
    case "$arg" in
        -n | --dry-run) DRY=1 ;;
        --no-aur) AUR=0 ;;
        --no-services) SERVICES=0 ;;
        --no-autostart) AUTOSTART=0 ;;
        --no-nvim) NVIM=0 ;;
        -h | --help)
            sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "unknown option: $arg (see --help)" >&2
            exit 2
            ;;
    esac
done

# ---------------------------------------------------------------- helpers ----

step() { printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die() {
    printf '\033[1;31merror:\033[0m %s\n' "$*" >&2
    exit 1
}

have() { command -v "$1" > /dev/null 2>&1; }

run() {
    if [ "$DRY" -eq 1 ]; then
        printf '    would run:'
        printf ' %q' "$@"
        printf '\n'
    else
        "$@"
    fi
}

# text usable on the right side of a sed s|...|...|
sed_escape() { printf '%s' "$1" | sed 's/[\\|&]/\\&/g'; }

problems=()

# ----------------------------------------------------------------- checks ----

[ -f /etc/arch-release ] || die "Arch Linux only (nvim/install.sh alone also works on Fedora and Debian)"
[ "$(id -u)" -ne 0 ] || die "run it as your user, not as root: makepkg refuses root and the configs go in your home"
have sudo || die "sudo is required: as root, install it and add your user to the wheel group"

TMP="$(mktemp -d)"
KEEPALIVE=
cleanup() {
    rm -rf "$TMP"
    [ -z "$KEEPALIVE" ] || kill "$KEEPALIVE" 2> /dev/null || true
}
trap cleanup EXIT

if [ "$DRY" -eq 0 ]; then
    sudo -v || die "sudo failed"
    # the whole install takes a while: keep sudo from asking again halfway
    while kill -0 "$$" 2> /dev/null; do
        sudo -n -v 2> /dev/null || true
        sleep 50
    done &
    KEEPALIVE=$!
fi

# -------------------------------------------------------------- packages ----

step "Packages (pacman -Syu)"
pkgs=("${PACKAGES[@]}")
if pacman -Q pulseaudio > /dev/null 2>&1; then
    # pipewire-pulse replaces pulseaudio, and --noconfirm refuses to remove it
    warn "pulseaudio is installed: keeping it instead of pipewire-pulse"
    for i in "${!pkgs[@]}"; do
        [ "${pkgs[$i]}" != pipewire-pulse ] || unset 'pkgs[i]'
    done
fi
run sudo pacman -Syu --needed --noconfirm "${pkgs[@]}" ||
    die "pacman failed: read the message above, fix it and run install.sh again"

aur_helper() {
    local h
    for h in yay paru; do
        if have "$h"; then
            echo "$h"
            return
        fi
    done
}

if [ "$AUR" -eq 1 ]; then
    step "AUR packages"
    helper="$(aur_helper)"
    if [ -z "$helper" ]; then
        info "no AUR helper: building yay from the AUR"
        run git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$TMP/yay-bin"
        run makepkg -si --noconfirm -D "$TMP/yay-bin"
        helper=yay
    fi
    case "$helper" in
        yay) helper_opts=(--answerdiff None --answerclean None --answeredit None) ;;
        paru) helper_opts=(--skipreview) ;;
    esac
    # one at a time: a package that fails to build does not stop the others
    for pkg in "${AUR_PACKAGES[@]}"; do
        if pacman -Q "$pkg" > /dev/null 2>&1; then
            info "ok    $pkg"
        else
            run "$helper" -S --needed --noconfirm "${helper_opts[@]}" "$pkg" || problems+=("AUR package $pkg did not install: $helper -S $pkg")
        fi
    done
fi

# ---------------------------------------------------------------- configs ----

step "Configs (setup.sh)"
setup_opts=()
[ "$DRY" -eq 0 ] || setup_opts=(-n)
"$DOTFILES/setup.sh" "${setup_opts[@]}" || problems+=("setup.sh could not link every config")

# -------------------------------------------------------------- wallpaper ----

step "Wallpaper"
run mkdir -p "$WALLPAPERS"
for src in "$DOTFILES"/wallpapers/*; do
    [ -f "$src" ] || continue
    if [ -e "$WALLPAPERS/${src##*/}" ]; then
        info "ok    $WALLPAPERS/${src##*/}"
    else
        info "copy  $WALLPAPERS/${src##*/}"
        run cp "$src" "$WALLPAPERS/"
    fi
done

# hyprpaper, hyprlock and wlogout hold the full path of the wallpaper (wallpaper.sh writes
# it there): on a machine with another home, point them to the copy in ~/wallpapers
hyprpaper_conf="$DOTFILES/hypr/hyprpaper.conf"
current="$(sed -n '/wallpaper {/,/}/ s/^[[:space:]]*path = //p' "$hyprpaper_conf" | head -n1)"
wallpaper="$current"
if [ ! -f "$wallpaper" ]; then
    wallpaper="$WALLPAPERS/${current##*/}"
    if [ ! -f "$wallpaper" ] && [ ! -f "$DOTFILES/wallpapers/${current##*/}" ]; then
        first="$(find "$DOTFILES/wallpapers" -maxdepth 1 -type f | sort | head -n1)"
        [ -n "$first" ] && wallpaper="$WALLPAPERS/${first##*/}"
    fi
    info "wallpaper: $wallpaper"
    new="$(sed_escape "$wallpaper")"
    run sed -i "/wallpaper {/,/}/ s|^\([[:space:]]*path = \).*|\1$new|" "$hyprpaper_conf"
    run sed -i "/background {/,/}/ s|path = .*|path = $new|" "$DOTFILES/hypr/hyprlock.conf"
    run sed -i "/window {/,/}/ s|url(\"[^\"]*\")|url(\"$new\")|" "$DOTFILES/wlogout/style.css"
else
    info "wallpaper: $wallpaper"
fi

# wlogout and the terminals read the pywal colors from ~/.cache/wal
if [ -f "$HOME/.cache/wal/colors.json" ]; then
    info "ok    pywal colors (~/.cache/wal)"
elif have wal || [ "$DRY" -eq 1 ]; then
    run wal -i "$wallpaper" -n -s -t -e -q || problems+=("wal failed: SUPER + Return in Hyprland makes the colors too")
else
    problems+=("wal is missing, no pywal colors yet: install python-pywal, then SUPER + Return")
fi

# --------------------------------------------------------------- services ----

if [ "$SERVICES" -eq 1 ]; then
    step "Services"
    if systemctl is-enabled --quiet bluetooth.service 2> /dev/null; then
        info "ok    bluetooth"
    else
        run sudo systemctl enable --now bluetooth.service || problems+=("could not enable bluetooth")
    fi
    if systemctl is-enabled --quiet NetworkManager.service 2> /dev/null; then
        info "ok    NetworkManager"
    else
        others=()
        for svc in iwd systemd-networkd dhcpcd netctl; do
            ! systemctl is-enabled --quiet "$svc.service" 2> /dev/null || others+=("$svc")
        done
        if [ ${#others[@]} -eq 0 ]; then
            run sudo systemctl enable --now NetworkManager.service || problems+=("could not enable NetworkManager")
        else
            # starting it now could cut the network the rest of the install downloads with
            run sudo systemctl enable NetworkManager.service || problems+=("could not enable NetworkManager")
            problems+=("NetworkManager starts at the next boot; ${others[*]} is enabled too: 'sudo systemctl disable ${others[*]}' if they fight over the network")
        fi
    fi
fi

# -------------------------------------------------------------- autostart ----

if [ "$AUTOSTART" -eq 1 ]; then
    step "Hyprland on tty1"
    login_shell="$(basename "$(getent passwd "$USER" | cut -d: -f7)")"
    case "$login_shell" in
        zsh) profile="$HOME/.zprofile" ;;
        bash) profile="$HOME/.bash_profile" ;;
        *) profile= ;;
    esac
    started_from="$(grep -lsE '^[^#]*exec[[:space:]]+(start-hyprland|[Hh]yprland)\b' \
        "$HOME/.zprofile" "$HOME/.zshrc" "$HOME/.bash_profile" "$HOME/.bashrc" "$HOME/.profile" | head -n1 || true)"
    if systemctl is-enabled --quiet display-manager.service 2> /dev/null; then
        info "a display manager is enabled, it starts the session"
    elif [ -n "$started_from" ]; then
        info "ok    already started from $started_from"
    elif [ -z "$profile" ]; then
        problems+=("login shell $login_shell: start Hyprland yourself (start-hyprland)")
    else
        info "added to $profile: logging in on tty1 starts Hyprland"
        if [ "$DRY" -eq 0 ]; then
            cat >> "$profile" << 'EOF'

# start Hyprland when logging in on tty1 (added by ~/dotfiles/install.sh)
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ "${XDG_VTNR:-0}" = 1 ]; then
    exec start-hyprland
fi
EOF
        fi
    fi
fi

# ----------------------------------------------------------------- neovim ----

if [ "$NVIM" -eq 1 ]; then
    step "Neovim (nvim/install.sh)"
    run "$DOTFILES/nvim/install.sh" || problems+=("nvim/install.sh failed, run it again to see why")
fi

# ------------------------------------------------------------------- done ----

step "Done"
if [ ${#problems[@]} -gt 0 ]; then
    for p in "${problems[@]}"; do
        warn "$p"
    done
fi
if [ "$DRY" -eq 1 ]; then
    info "dry run: nothing was changed"
else
    info "Reboot, then log in on tty1: Hyprland starts with everything in place."
fi
