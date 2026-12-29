#!/usr/bin/env bash
# install.sh — One-command Linux installer for antify.
#
# Usage (remote):
#   curl -fsSL https://raw.githubusercontent.com/Artyomza312/antify/main/install.sh | bash
#
# Usage (from a cloned repo):
#   ./install.sh
#
# Optional environment variables:
#   ANTIFY_HOME      Where to clone/update the repo (default: ~/.local/share/antify-src)
#   ANTIFY_REPO_URL  Git repository URL (default: https://github.com/Artyomza312/antify.git)
#   ANTIFY_BRANCH    Branch to install (default: main)
#   ANTIFY_BIN_DIR   Where to link the `antify` command (default: ~/.local/bin)
#   ANTIFY_SKIP_PULL Set to 1 to skip `git pull` when updating an existing checkout

set -euo pipefail

REPO_URL="${ANTIFY_REPO_URL:-https://github.com/Artyomza312/antify.git}"
BRANCH="${ANTIFY_BRANCH:-main}"
INSTALL_DIR="${ANTIFY_HOME:-$HOME/.local/share/antify-src}"
BIN_DIR="${ANTIFY_BIN_DIR:-$HOME/.local/bin}"
APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/512x512/apps"

info() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

if [ "$(uname -s)" != "Linux" ]; then
  die "antify's one-command installer currently targets Linux only."
fi

# Ensure common user tool dirs are visible on PATH for this run.
export PATH="$HOME/.blood/bin:$HOME/.local/bin:$PATH"

# Detect if we're running directly inside an existing antify checkout.
SCRIPT_SRC="${BASH_SOURCE[0]:-}"
if [ -n "$SCRIPT_SRC" ] && [ -f "$SCRIPT_SRC" ]; then
  LOCAL_ROOT="$(cd "$(dirname "$SCRIPT_SRC")" && pwd)"
  if [ -f "$LOCAL_ROOT/app/bloodify/build-linux.sh" ] && [ -f "$LOCAL_ROOT/app/bloodify/package.blood" ]; then
    INSTALL_DIR="$LOCAL_ROOT"
    FROM_LOCAL=1
  else
    FROM_LOCAL=0
  fi
else
  FROM_LOCAL=0
fi

print_dep_hints() {
  cat >&2 <<'EOF'

Install the build dependencies for your distro:
  Arch / Manjaro:
    sudo pacman -S --needed git clang pkgconf pipewire glib2 harfbuzz curl python ffmpeg yt-dlp
  Ubuntu / Debian:
    sudo apt update && sudo apt install -y git clang pkg-config libpipewire-0.3-dev libglib2.0-dev libharfbuzz-dev curl python3 ffmpeg yt-dlp
  Fedora:
    sudo dnf install -y git clang pkgconf-pkg-config pipewire-devel glib2-devel harfbuzz-devel curl python3 ffmpeg yt-dlp

EOF
}

missing_req=()
for cmd in git clang pkg-config python3; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    missing_req+=("$cmd")
  fi
done

if [ "${#missing_req[@]}" -gt 0 ]; then
  warn "missing required build tool(s): ${missing_req[*]}"
  print_dep_hints
  exit 1
fi

missing_libs=()
for lib in libpipewire-0.3 glib-2.0 harfbuzz; do
  if ! pkg-config --exists "$lib" 2>/dev/null; then
    missing_libs+=("$lib")
  fi
done
if [ "${#missing_libs[@]}" -gt 0 ]; then
  warn "missing required development library/libraries: ${missing_libs[*]}"
  print_dep_hints
  exit 1
fi

if ! command -v blood >/dev/null 2>&1; then
  cat >&2 <<'EOF'
error: the Blood compiler ('blood') was not found on PATH or in ~/.blood/bin.
Install Blood (0.0.23+) first, make sure ~/.blood/bin/blood is executable, and re-run this installer.
EOF
  exit 1
fi

info "Using Blood: $(command -v blood) ($(blood --version 2>/dev/null || echo 'version unknown'))"

if [ "$FROM_LOCAL" -eq 1 ]; then
  info "Installing from local checkout: $INSTALL_DIR"
elif [ -d "$INSTALL_DIR/.git" ]; then
  info "Updating existing checkout: $INSTALL_DIR"
  if [ "${ANTIFY_SKIP_PULL:-0}" != "1" ]; then
    git -C "$INSTALL_DIR" fetch --depth 1 origin "$BRANCH"
    git -C "$INSTALL_DIR" checkout "$BRANCH"
    git -C "$INSTALL_DIR" pull --ff-only origin "$BRANCH"
  fi
else
  info "Cloning antify ($BRANCH) into $INSTALL_DIR"
  mkdir -p "$(dirname "$INSTALL_DIR")"
  git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
fi

info "Building antify release bundle..."
(
  cd "$INSTALL_DIR"
  bash app/bloodify/build-linux.sh
)

BUILT_BIN="$INSTALL_DIR/out/antify-linux/antify"
if [ ! -x "$BUILT_BIN" ]; then
  die "build finished, but executable was not found at $BUILT_BIN"
fi

info "Installing command symlink to $BIN_DIR/antify"
mkdir -p "$BIN_DIR"
ln -sf "$BUILT_BIN" "$BIN_DIR/antify"

if [ -f "$INSTALL_DIR/out/antify-linux/antify.desktop" ]; then
  info "Installing desktop entry to $APPS_DIR/antify.desktop"
  mkdir -p "$APPS_DIR"
  cp "$INSTALL_DIR/out/antify-linux/antify.desktop" "$APPS_DIR/antify.desktop"
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
  fi
fi

if [ -f "$INSTALL_DIR/out/antify-linux/antify.png" ]; then
  mkdir -p "$ICON_DIR"
  cp "$INSTALL_DIR/out/antify-linux/antify.png" "$ICON_DIR/antify.png"
fi

echo
info "antify installed successfully!"
echo "  Run:      antify"
echo "  Binary:   $BIN_DIR/antify -> $BUILT_BIN"
echo "  Source:   $INSTALL_DIR"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    warn "$BIN_DIR is not on your PATH yet. Add this to your shell config:"
    echo "    export PATH=\"$BIN_DIR:\$PATH\""
    ;;
esac

# Check optional Ask AI / download tools (non-fatal).
opt_missing=()
for cmd in agy yt-dlp ffmpeg; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    opt_missing+=("$cmd")
  fi
done
if [ "${#opt_missing[@]}" -gt 0 ]; then
  echo
  warn "optional Ask AI / download tool(s) not found: ${opt_missing[*]}"
  echo "  Local playback works without them."
  echo "  For Ask AI music discovery & downloads, install yt-dlp + ffmpeg + Antigravity CLI (agy) and run: agy login"
fi

echo
echo "  Proxy tip: if you use a local VPN proxy (e.g. Hiddify on 127.0.0.1:12334),"
echo "  antify detects it automatically. Override anytime with ANTIFY_PROXY_URL=..."
