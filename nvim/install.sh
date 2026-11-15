#!/usr/bin/env bash
#
# Installs everything this Neovim config needs on Ubuntu under WSL, then provisions it.
# (`wsl` branch: on a native Linux desktop, use the script of the `main` branch.)
#
#   ./install.sh [--no-link] [--no-lean] [--no-provision]
#
# Supported: Ubuntu on WSL 2 (Debian on WSL works the same way).
# Safe to run again: whatever is already there and recent enough is left alone.
#
# What the config needs and why:
#   neovim >= 0.12            vim.lsp.config/enable, nvim-treesitter `main`
#   tree-sitter-cli >= 0.26.1 nvim-treesitter compiles the parsers itself
#   gcc, make                 parsers, moveline.nvim
#   rustup + Rust 1.83        moveline.nvim is built from source, and only with an old rustc
#   node + npm                mason: pyright, ts_ls, eslint, html/css/json/yaml/bash, prettierd...
#   python3 + venv            mason: debugpy
#   go                        mason: gopls, delve
#   git, curl, unzip, tar...  lazy.nvim and mason downloads
#   ripgrep, fd               telescope
#   win32yank.exe             Windows clipboard (clipboard=unnamedplus), see lua/core/options.lua
#   wslu (wslview)            `gx` opens links and files with the Windows default application
#   xxd                       :Bin (hex view)
#   ICU library               marksman (markdown language server) is a .NET binary
#   elan                      Lean 4 toolchain: `lake serve` is the Lean language server
#   a Nerd Font               icons (lualine, neo-tree, alpha, diagnostics): to install on the
#                             Windows side, the terminal is a Windows application

set -euo pipefail

MIN_NVIM=0.12.0
MIN_TREE_SITTER=0.26.1
MIN_NODE=20.0.0
MIN_GO=1.21.0   # first release able to fetch the toolchain a module asks for
MOVELINE_RUST=1.83.0 # keep in sync with lua/plugins/moveline.lua

LINK=1 LEAN=1 PROVISION=1
for arg in "$@"; do
    case "$arg" in
        --no-link) LINK=0 ;;
        --no-lean) LEAN=0 ;;
        --no-provision) PROVISION=0 ;;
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

CONFIG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ---------------------------------------------------------------- helpers ----

step() { printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die() {
    printf '\033[1;31merror:\033[0m %s\n' "$*" >&2
    exit 1
}

have() { command -v "$1" > /dev/null 2>&1; }

# ver_ge A B: is version A >= version B?
ver_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]; }

# first x.y[.z] found in the output of a command, empty if the command is missing/broken
version_of() { "$@" 2> /dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1 || true; }

# recent_enough MIN cmd [args...]
recent_enough() {
    local min="$1" v
    shift
    have "$1" || return 1
    v="$(version_of "$@")"
    [ -n "$v" ] && ver_ge "$v" "$min"
}

if [ "$(id -u)" -eq 0 ]; then
    SUDO=()
else
    have sudo || die "sudo is required (or run this script as root)"
    SUDO=(sudo)
fi
as_root() { "${SUDO[@]}" "$@"; }

fetch() { curl --fail --location --silent --show-error --retry 3 "$@"; }

case "$(uname -m)" in
    x86_64 | amd64) NVIM_ARCH=x86_64 TS_ARCH=x64 GO_ARCH=amd64 ;;
    aarch64 | arm64) NVIM_ARCH=arm64 TS_ARCH=arm64 GO_ARCH=arm64 ;;
    *) die "unsupported architecture: $(uname -m)" ;;
esac

# tools installed for the current user land here; make them visible to this script
# (the rustup/elan installers add them to the shell profile for later sessions)
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.elan/bin:/usr/local/go/bin:/usr/local/bin:$PATH"

# ----------------------------------------------------------------- distro ----

[ -r /etc/os-release ] || die "/etc/os-release not found: cannot tell which distribution this is"
# shellcheck disable=SC1091
. /etc/os-release

DISTRO=
for id in ${ID:-} ${ID_LIKE:-}; do
    case "$id" in
        debian | ubuntu) DISTRO=debian ;;
    esac
    [ -n "$DISTRO" ] && break
done
[ -n "$DISTRO" ] || die "unsupported distribution: ${PRETTY_NAME:-unknown} (this branch targets Ubuntu on WSL)"

IS_WSL=0
if [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/sys/kernel/osrelease 2> /dev/null; then
    IS_WSL=1
else
    warn "this does not look like WSL: the Windows integration (clipboard, wslview) will not work"
fi

# --------------------------------------------------------- system packages ----

# version apt would install for a package, empty if there is none
apt_candidate() {
    apt-cache policy "$1" 2> /dev/null | awk '/Candidate:/ { print $2 }' |
        sed 's/^[0-9]*://' | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?' || true
}

install_packages_debian() {
    export DEBIAN_FRONTEND=noninteractive
    as_root apt-get update
    local pkgs=(
        ca-certificates git curl wget unzip tar gzip xz-utils
        build-essential
        python3 python3-pip python3-venv
        ripgrep fd-find
        xxd
    )

    # the ICU package is named after its version (libicu72, libicu76...)
    local icu
    icu="$(apt-cache search --names-only '^libicu[0-9]+$' | awk '{ print $1 }' | sort -V | tail -n1)"
    [ -n "$icu" ] && pkgs+=("$icu")

    # these are too old on most Debian/Ubuntu releases: take the package only when it is
    # recent enough, the upstream builds are installed further down otherwise
    local v
    if ! recent_enough "$MIN_NVIM" nvim --version; then
        v="$(apt_candidate neovim)"
        [ -n "$v" ] && ver_ge "$v" "$MIN_NVIM" && pkgs+=(neovim)
    fi
    if ! recent_enough "$MIN_TREE_SITTER" tree-sitter --version; then
        v="$(apt_candidate tree-sitter-cli)"
        [ -n "$v" ] && ver_ge "$v" "$MIN_TREE_SITTER" && pkgs+=(tree-sitter-cli)
    fi
    if ! recent_enough "$MIN_NODE" node --version || ! have npm; then
        # (the NodeSource nodejs bundles npm and conflicts with Debian's npm package)
        v="$(apt_candidate nodejs)"
        if [ -n "$v" ] && ver_ge "$v" "$MIN_NODE"; then
            pkgs+=(nodejs)
            apt-cache policy nodejs | grep -q nodesource || pkgs+=(npm)
        fi
    fi
    if ! recent_enough "$MIN_GO" go version; then
        v="$(apt_candidate golang-go)"
        [ -n "$v" ] && ver_ge "$v" "$MIN_GO" && pkgs+=(golang-go)
    fi

    as_root apt-get install -y --no-install-recommends "${pkgs[@]}"
}

# ------------------------------------------------- tools from upstream ----
# Used when the distribution has no package, or one that is too old.

install_nvim_upstream() {
    local name="nvim-linux-$NVIM_ARCH"
    info "installing the official Neovim stable build in /opt/$name"
    fetch -o "$TMP/nvim.tar.gz" "https://github.com/neovim/neovim/releases/download/stable/$name.tar.gz"
    as_root rm -rf "/opt/$name"
    as_root tar -C /opt -xzf "$TMP/nvim.tar.gz"
    as_root ln -sf "/opt/$name/bin/nvim" /usr/local/bin/nvim
    hash -r
}

install_tree_sitter_upstream() {
    info "installing the official tree-sitter CLI build in /usr/local/bin"
    fetch -o "$TMP/tree-sitter.gz" \
        "https://github.com/tree-sitter/tree-sitter/releases/latest/download/tree-sitter-linux-$TS_ARCH.gz"
    gunzip -f "$TMP/tree-sitter.gz"
    chmod +x "$TMP/tree-sitter"
    "$TMP/tree-sitter" --version > /dev/null 2>&1 ||
        die "the official tree-sitter build does not run here (glibc too old?): install tree-sitter-cli >= $MIN_TREE_SITTER yourself"
    as_root install -m 0755 "$TMP/tree-sitter" /usr/local/bin/tree-sitter
    hash -r
}

install_node_upstream() {
    info "installing Node.js LTS from NodeSource"
    fetch -o "$TMP/nodesource.sh" https://deb.nodesource.com/setup_lts.x
    as_root bash "$TMP/nodesource.sh"
    as_root apt-get install -y nodejs
    hash -r
}

install_go_upstream() {
    local version
    version="$(fetch 'https://go.dev/VERSION?m=text' | head -n1)"
    [ -n "$version" ] || die "could not find the latest Go version"
    info "installing $version in /usr/local/go"
    fetch -o "$TMP/go.tar.gz" "https://go.dev/dl/$version.linux-$GO_ARCH.tar.gz"
    as_root rm -rf /usr/local/go
    as_root tar -C /usr/local -xzf "$TMP/go.tar.gz"
    as_root ln -sf /usr/local/go/bin/go /usr/local/bin/go
    as_root ln -sf /usr/local/go/bin/gofmt /usr/local/bin/gofmt
    hash -r
}

# moveline.nvim depends on mlua 0.8, which a recent rustc refuses to compile: its build
# (lua/plugins/moveline.lua) picks the $MOVELINE_RUST toolchain when rustup has it
install_rust() {
    if ! have rustup; then
        if have cargo; then
            warn "cargo is installed without rustup: cannot add Rust $MOVELINE_RUST for moveline.nvim"
            warn "(if its build fails, alt+up/down fall back to the builtin :move)"
            return
        fi
        info "installing rustup (in ~/.cargo)"
        fetch -o "$TMP/rustup.sh" https://sh.rustup.rs
        sh "$TMP/rustup.sh" -y --profile minimal --default-toolchain stable
        hash -r
    fi
    # a default toolchain, so that plain `cargo` works too
    rustup toolchain list 2> /dev/null | grep -q default || rustup default stable
    rustup toolchain list | grep -q "^$MOVELINE_RUST" ||
        rustup toolchain install "$MOVELINE_RUST" --profile minimal
}

install_elan() {
    info "installing elan (in ~/.elan) with the stable Lean toolchain"
    fetch -o "$TMP/elan-init.sh" https://elan.lean-lang.org/elan-init.sh
    sh "$TMP/elan-init.sh" -y --default-toolchain stable
    hash -r
}

# win32yank.exe is a Windows program: WSL runs it through interop, wherever it is stored
install_win32yank() {
    if have win32yank.exe; then
        info "win32yank.exe already installed ($(command -v win32yank.exe))"
        return
    fi
    if [ "$NVIM_ARCH" != x86_64 ]; then
        warn "no win32yank build for $(uname -m): the clipboard falls back to clip.exe/powershell.exe"
        return
    fi
    fetch -o "$TMP/win32yank.zip" \
        https://github.com/equalsraf/win32yank/releases/latest/download/win32yank-x64.zip
    unzip -q -o "$TMP/win32yank.zip" win32yank.exe -d "$TMP"
    as_root install -m 0755 "$TMP/win32yank.exe" /usr/local/bin/win32yank.exe
    info "installed /usr/local/bin/win32yank.exe"
}

install_wslu() {
    if have wslview; then
        info "wslview already installed"
        return
    fi
    # not packaged on every Ubuntu release; nvim falls back to explorer.exe without it
    if as_root apt-get install -y --no-install-recommends wslu > /dev/null 2>&1; then
        info "installed wslu (wslview)"
    else
        warn "wslu is not available on this release: links open with explorer.exe instead"
    fi
}

check_wsl_environment() {
    local tool path
    # a Windows node/npm found through the Windows PATH breaks every npm-based mason package
    for tool in node npm; do
        path="$(command -v "$tool" || true)"
        case "$path" in
            /mnt/*) warn "$tool resolves to the Windows one ($path): the Linux one must come first in PATH" ;;
        esac
    done
    case "$CONFIG_DIR" in
        /mnt/*) warn "this repository is on the Windows filesystem ($CONFIG_DIR): clone it inside WSL (~/...), file access is much faster there" ;;
    esac
}

# ------------------------------------------------------------------ config ----

link_config() {
    local target="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
    if [ "$(readlink -f "$target" 2> /dev/null || true)" = "$(readlink -f "$CONFIG_DIR")" ]; then
        info "$target already points to $CONFIG_DIR"
        return
    fi
    if [ -e "$target" ] || [ -L "$target" ]; then
        local backup
        backup="$target.bak.$(date +%Y%m%d-%H%M%S)"
        info "existing config moved to $backup"
        mv "$target" "$backup"
    fi
    mkdir -p "$(dirname "$target")"
    ln -s "$CONFIG_DIR" "$target"
    info "$target -> $CONFIG_DIR"
}

provision() {
    step "Neovim plugins (versions from lazy-lock.json)"
    nvim --headless "+Lazy! restore" +qa
    echo

    step "Treesitter parsers, language servers, formatters, debug adapters"
    info "this downloads and builds a lot the first time, be patient"
    nvim --headless "+lua require('core.bootstrap').run()"
}

# -------------------------------------------------------------------- main ----

step "System packages ($DISTRO)"
"install_packages_$DISTRO"

step "Neovim >= $MIN_NVIM"
recent_enough "$MIN_NVIM" nvim --version || install_nvim_upstream
recent_enough "$MIN_NVIM" nvim --version || die "nvim is still older than $MIN_NVIM: $(command -v nvim || echo 'not found')"
info "$(nvim --version | head -n1) ($(command -v nvim))"

step "Rust (rustup, toolchain $MOVELINE_RUST for moveline.nvim)"
install_rust
info "$(cargo --version 2> /dev/null || echo 'cargo not found')"

step "tree-sitter CLI >= $MIN_TREE_SITTER"
recent_enough "$MIN_TREE_SITTER" tree-sitter --version || install_tree_sitter_upstream
recent_enough "$MIN_TREE_SITTER" tree-sitter --version || die "tree-sitter is still older than $MIN_TREE_SITTER"
info "$(tree-sitter --version)"

step "Node.js >= $MIN_NODE"
recent_enough "$MIN_NODE" node --version || install_node_upstream
have npm || die "npm not found"
info "node $(node --version), npm $(npm --version)"

step "Go >= $MIN_GO"
recent_enough "$MIN_GO" go version || install_go_upstream
info "$(go version)"

if [ "$LEAN" -eq 1 ]; then
    step "Lean 4 (elan)"
    have lake || install_elan
    info "$(lake --version 2> /dev/null || echo 'lake not found')"
fi

step "Windows integration (clipboard, links)"
install_win32yank
install_wslu
if [ "$IS_WSL" -eq 1 ]; then
    check_wsl_environment
fi

if [ "$LINK" -eq 1 ]; then
    step "Config"
    link_config
fi

if [ "$PROVISION" -eq 1 ]; then
    provision
fi

step "Done"
info "Restart your shell so that ~/.cargo/bin and ~/.elan/bin are on your PATH, then run nvim."
info ":checkhealth, :Mason and :Lazy show the state of everything installed here."
info "Icons: install a Nerd Font on Windows (https://www.nerdfonts.com, e.g. JetBrainsMono) and"
info "select it in Windows Terminal: Settings > Profiles > Ubuntu > Appearance > Font face."
