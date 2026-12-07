#!/usr/bin/env bash
#
# Turns an Arch install (archinstall with the Hyprland profile, or a bare one) into this
# desktop: Hyprland, waybar, rofi, dunst, wlogout, alacritty, the HUD, the wallpaper, Neovim.
#
# One line, from a terminal or a tty, as your user:
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/Sebb57/dotfiles/main/install.sh)
#
# or from a clone: ~/dotfiles/install.sh
#
# What it does:
#   0. clones the repo to ~/dotfiles if it runs on its own (git installed if needed)
#   1. system update and packages from the Arch repos; pulseaudio is replaced by
#      pipewire (the volume keys use wpctl)
#   2. AUR packages (pywal, wlogout, spotify), yay built first if needed      --no-aur
#   3. configs linked into ~/.config by setup.sh (an existing config is
#      kept as <name>.bak.<date>)
#   4. wallpapers/ copied to ~/wallpapers, pywal colors generated
#   5. NetworkManager and bluetooth enabled; other network services
#      (systemd-networkd, iwd, dhcpcd) disabled from the next boot            --no-services
#   6. Hyprland started when logging in on tty1, unless a display
#      manager (sddm...) is enabled                                           --no-autostart
#   7. Neovim: nvim/install.sh (plugins, language servers...)                 --no-nvim
#   then offers to reboot.
#
# sudo asks for the password once. Safe to run again: what is there is left alone.
# Everything is also written to ~/.cache/dotfiles-install.log
#
#   -n, --dry-run   show what would be done, change nothing (the repo is still cloned)
#   -h, --help      this help

set -euo pipefail

REPO_URL="${DOTFILES_REPO:-https://github.com/Sebb57/dotfiles.git}"
MIN_HYPRLAND=0.57.0 # hypr/hyprland.lua: Lua config

DRY=0 AUR=1 SERVICES=1 AUTOSTART=1 NVIM=1
for arg in "$@"; do
    case "$arg" in
        -n | --dry-run) DRY=1 ;;
        --no-aur) AUR=0 ;;
        --no-services) SERVICES=0 ;;
        --no-autostart) AUTOSTART=0 ;;
        --no-nvim) NVIM=0 ;;
        -h | --help)
            sed -n '2,/^$/p' "${BASH_SOURCE[0]:-}" 2> /dev/null | sed 's/^# \{0,1\}//'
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

installed() { pacman -Q "$1" > /dev/null 2>&1; }
enabled() { systemctl is-enabled --quiet "$1" 2> /dev/null; }

# ver_ge A B: is version A >= version B?
ver_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]; }

# text usable on the right side of a sed s|...|...|
sed_escape() { printf '%s' "$1" | sed 's/[\\|&]/\\&/g'; }

# ----------------------------------------------------------------- checks ----

[ -f /etc/arch-release ] || die "Arch Linux only (nvim/install.sh alone also works on Fedora and Debian)"
[ "$(id -u)" -ne 0 ] || die "run it as your user, not as root: makepkg refuses root and the configs go in your home"
have sudo || die "sudo is required: as root, install it and add your user to the wheel group"

# -------------------------------------------------------------- bootstrap ----
# Fetched alone (curl): clone the repo, then run the copy that comes with it.

here="$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" 2> /dev/null && pwd || true)"
if [ ! -f "$here/setup.sh" ] || [ ! -d "$here/hypr" ]; then
    target="${DOTFILES_DIR:-$HOME/dotfiles}"
    step "Dotfiles repo ($target)"
    have git || sudo pacman -S --needed --noconfirm git || die "could not install git"
    if [ -d "$target/.git" ]; then
        git -C "$target" pull --ff-only || warn "could not update $target, using it as it is"
    elif [ -e "$target" ]; then
        die "$target exists and is not a git clone: move it away, or set DOTFILES_DIR"
    else
        git clone "$REPO_URL" "$target"
    fi
    # curl | bash: give the prompts the terminal back
    if [ ! -t 0 ] && (: < /dev/tty) 2> /dev/null; then
        exec "$target/install.sh" "$@" < /dev/tty
    fi
    exec "$target/install.sh" "$@"
fi
DOTFILES="$here"
WALLPAPERS="$HOME/wallpapers" # where hypr/Scripts/wallpaper.sh (SUPER + Return) looks

PACKAGES=(
    # Hyprland and what hypr/conf starts or binds
    hyprland hyprpaper hyprlock xdg-desktop-portal-hyprland
    waybar rofi dunst libnotify
    kitty alacritty thunar firefox neovim
    # sound, network and bluetooth (waybar blocks, HUD pages)
    pipewire pipewire-pulse pipewire-alsa wireplumber libpulse pavucontrol
    networkmanager bluez bluez-utils blueman
    # scripts and HUD panels
    python jq playerctl brightnessctl upower cava chafa htop psmisc
    grim slurp wl-clipboard zenity imagemagick
    # fonts: FiraCode Nerd (waybar, HUD), Fira Code (alacritty), JetBrains Mono (hyprlock),
    # Fira Sans (wlogout)
    ttf-firacode-nerd ttf-fira-code ttf-jetbrains-mono-nerd ttf-jetbrains-mono ttf-fira-sans
    woff2-font-awesome noto-fonts noto-fonts-emoji
    # to build the AUR packages
    git base-devel
)

AUR_PACKAGES=(
    python-pywal # wal: colors from the wallpaper
    wlogout      # power screen
    spotify      # SUPER + S, the music HUD follows it first
)

# ----------------------------------------------------------------- start ----

mkdir -p "$HOME/.cache"
LOG="$HOME/.cache/dotfiles-install.log"
exec > >(tee -a "$LOG") 2>&1
printf '\n----- %s: install.sh %s\n' "$(date '+%F %T')" "$*"

problems=()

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
pulse=()
if installed pulseaudio; then
    for pkg in pulseaudio pulseaudio-alsa pulseaudio-bluetooth pulseaudio-equalizer pulseaudio-jack \
        pulseaudio-lirc pulseaudio-rtp pulseaudio-zeroconf; do
        ! installed "$pkg" || pulse+=("$pkg")
    done
fi
if [ ${#pulse[@]} -gt 0 ]; then
    info "replacing ${pulse[*]} with pipewire: the volume keys use wpctl"
    run sudo pacman -Rdd --noconfirm "${pulse[@]}"
fi
run sudo pacman -Syu --needed --noconfirm "${PACKAGES[@]}" ||
    die "pacman failed: read the message above, fix it and run install.sh again"

hypr_version="$(Hyprland --version 2> /dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
if [ -n "$hypr_version" ] && ! ver_ge "$hypr_version" "$MIN_HYPRLAND"; then
    problems+=("Hyprland $hypr_version is too old for this config (Lua, >= $MIN_HYPRLAND)")
fi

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
        if installed "$pkg"; then
            info "ok    $pkg"
        else
            run "$helper" -S --needed --noconfirm "${helper_opts[@]}" "$pkg" ||
                problems+=("AUR package $pkg did not install: $helper -S $pkg")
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

# wlogout reads the pywal colors from ~/.cache/wal
if [ -f "$HOME/.cache/wal/colors.json" ]; then
    info "ok    pywal colors (~/.cache/wal)"
elif have wal || [ "$DRY" -eq 1 ]; then
    run wal -i "$wallpaper" -n -s -t -e -q ||
        problems+=("wal failed: SUPER + Return in Hyprland makes the colors too")
else
    problems+=("wal is missing, no pywal colors yet: install python-pywal, then SUPER + Return")
fi

# --------------------------------------------------------------- services ----

if [ "$SERVICES" -eq 1 ]; then
    step "Services"
    if enabled bluetooth.service; then
        info "ok    bluetooth"
    else
        run sudo systemctl enable --now bluetooth.service || problems+=("could not enable bluetooth")
    fi

    # waybar and the HUD (wifi page) talk to NetworkManager
    if enabled NetworkManager.service; then
        info "ok    NetworkManager"
    else
        others=()
        for unit in systemd-networkd.service systemd-networkd.socket iwd.service dhcpcd.service netctl.service; do
            ! enabled "$unit" || others+=("$unit")
        done
        if [ ${#others[@]} -eq 0 ]; then
            run sudo systemctl enable --now NetworkManager.service ||
                problems+=("could not enable NetworkManager")
        else
            # swapping them now would cut the network the rest of the install downloads with
            info "NetworkManager replaces ${others[*]} from the next boot"
            run sudo systemctl disable "${others[@]}" || problems+=("could not disable ${others[*]}")
            run sudo systemctl enable NetworkManager.service || problems+=("could not enable NetworkManager")
            problems+=("after the reboot, wifi has to be chosen again: SUPER + Escape, wifi page (or nmtui)")
        fi
    fi
fi

# -------------------------------------------------------------- autostart ----

if [ "$AUTOSTART" -eq 1 ]; then
    step "Starting Hyprland"
    login_shell="$(basename "$(getent passwd "$USER" | cut -d: -f7)")"
    case "$login_shell" in
        zsh) profile="$HOME/.zprofile" ;;
        bash) profile="$HOME/.bash_profile" ;;
        *) profile= ;;
    esac
    started_from="$(grep -lsE '^[^#]*exec[[:space:]]+(start-hyprland|[Hh]yprland)\b' \
        "$HOME/.zprofile" "$HOME/.zshrc" "$HOME/.bash_profile" "$HOME/.bashrc" "$HOME/.profile" | head -n1 || true)"
    if enabled display-manager.service; then
        dm="$(basename "$(readlink -f /etc/systemd/system/display-manager.service)" .service)"
        info "ok    $dm starts it: pick the Hyprland session on its login screen"
    elif [ -n "$started_from" ]; then
        info "ok    started from $started_from on tty1"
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
    run "$DOTFILES/nvim/install.sh" || problems+=("nvim/install.sh failed: run it again to see why")
fi

# ------------------------------------------------------------------- done ----

step "Done"
if [ ${#problems[@]} -gt 0 ]; then
    for p in "${problems[@]}"; do
        warn "$p"
    done
fi
info "log: $LOG"
if [ "$DRY" -eq 1 ]; then
    info "dry run: nothing was changed"
    exit 0
fi

info "Reboot to start the new session."
if [ -t 0 ]; then
    read -r -p "    Reboot now? [y/N] " answer
    case "$answer" in
        y* | Y* | o* | O*) systemctl reboot ;;
    esac
fi
