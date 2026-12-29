#!/usr/bin/env bash
# install.sh — One-command Linux installer for antify.
#
# By default, downloads the latest prebuilt binary release from GitHub (no Blood compiler needed!).
# Falls back cleanly to building from source if no matching release is found or --from-source is passed.
#
# Usage (remote):
#   curl -fsSL https://raw.githubusercontent.com/Artyomza312/antify/main/install.sh | bash
#
# Usage (force source build):
#   curl -fsSL https://raw.githubusercontent.com/Artyomza312/antify/main/install.sh | bash -s -- --from-source
#
# Optional environment variables:
#   ANTIFY_PREFIX    Install prefix for prebuilt binary (default: ~/.local)
#   ANTIFY_HOME      Where to clone/update source for --from-source (default: ~/.local/share/antify-src)
#   ANTIFY_REPO      GitHub owner/repo (default: Artyomza312/antify)
#   ANTIFY_BRANCH    Branch for source build (default: main)
#   ANTIFY_BIN_DIR   Where to place the `antify` symlink (default: $ANTIFY_PREFIX/bin)
#   ANTIFY_FROM_SOURCE=1  Same as --from-source

set -euo pipefail

REPO="${ANTIFY_REPO:-Artyomza312/antify}"
REPO_URL="https://github.com/${REPO}.git"
BRANCH="${ANTIFY_BRANCH:-main}"
PREFIX="${ANTIFY_PREFIX:-$HOME/.local}"
BIN_DIR="${ANTIFY_BIN_DIR:-$PREFIX/bin}"
DEST_DIR="$PREFIX/share/antify"
APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/512x512/apps"
INSTALL_DIR="${ANTIFY_HOME:-$HOME/.local/share/antify-src}"
ARCH="$(uname -m)"
FROM_SOURCE="${ANTIFY_FROM_SOURCE:-0}"

for arg in "$@"; do
  case "$arg" in
    --from-source) FROM_SOURCE=1 ;;
    -h|--help)
      sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
  esac
done

info() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

if [ "$(uname -s)" != "Linux" ]; then
  die "antify's one-command installer currently targets Linux only."
fi

export PATH="$HOME/.blood/bin:$HOME/.local/bin:$PATH"

check_optional_tools() {
  local opt_missing=()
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
}

check_path_hint() {
  case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *)
      echo
      warn "$BIN_DIR is not on your PATH yet. Add this to your shell config:"
      echo "    export PATH=\"$BIN_DIR:\$PATH\""
      ;;
  esac
}

install_prebuilt() {
  command -v curl >/dev/null 2>&1 || return 1
  command -v tar >/dev/null 2>&1 || return 1

  local asset="antify-linux-${ARCH}.tar.gz"
  local url="https://github.com/${REPO}/releases/latest/download/${asset}"
  local tmp
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'" RETURN

  info "Trying prebuilt release binary: $asset"
  if ! curl -fL --retry 2 --connect-timeout 10 -o "$tmp/$asset" "$url" 2>/dev/null; then
    warn "No prebuilt release found at $url — falling back to building from source."
    return 1
  fi

  info "Extracting $asset..."
  tar -xzf "$tmp/$asset" -C "$tmp"
  if [ ! -x "$tmp/antify/install-bin.sh" ]; then
    warn "Prebuilt archive is missing install-bin.sh — falling back to source build."
    return 1
  fi

  ANTIFY_PREFIX="$PREFIX" bash "$tmp/antify/install-bin.sh"
  if [ "$BIN_DIR" != "$PREFIX/bin" ]; then
    mkdir -p "$BIN_DIR"
    if [ -d "$DEST_DIR/lib" ]; then
      cat > "$BIN_DIR/antify" <<WRAP
#!/bin/sh
export LD_LIBRARY_PATH="$DEST_DIR/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
exec "$DEST_DIR/antify" "\$@"
WRAP
      chmod +x "$BIN_DIR/antify"
    else
      ln -sf "$DEST_DIR/antify" "$BIN_DIR/antify"
    fi
  fi

  echo
  info "antify installed from prebuilt release!"
  echo "  Run:      antify"
  echo "  Binary:   $BIN_DIR/antify -> $DEST_DIR/antify"
  check_path_hint
  check_optional_tools
  echo
  echo "  Proxy tip: open Settings -> Proxy / VPN inside antify to toggle it on/off or change the port (default 127.0.0.1:12334)."
  return 0
}

if [ "$FROM_SOURCE" != "1" ]; then
  if install_prebuilt; then
    exit 0
  fi
fi

# --- Source build fallback ---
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
Install Blood (0.0.23+) first, or download a prebuilt binary / AppImage from GitHub Releases.
EOF
  exit 1
fi

info "Using Blood: $(command -v blood) ($(blood --version 2>/dev/null || echo 'version unknown'))"

if [ "${FROM_LOCAL:-0}" -eq 1 ]; then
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
info "antify built and installed successfully!"
echo "  Run:      antify"
echo "  Binary:   $BIN_DIR/antify -> $BUILT_BIN"
echo "  Source:   $INSTALL_DIR"
check_path_hint
check_optional_tools
echo
echo "  Proxy tip: open Settings -> Proxy / VPN inside antify to toggle it on/off or change the port (default 127.0.0.1:12334)."
