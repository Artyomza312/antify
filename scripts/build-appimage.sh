#!/usr/bin/env bash
# build-appimage.sh — Packages out/antify-linux/ into:
#   1. out/antify-linux-x86_64.tar.gz   (portable prebuilt binary tarball)
#   2. out/Antify-x86_64.AppImage       (standalone AppImage bundle)
#
# Never includes personal audio downloads, .antify-session/, or play history.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
SRC="out/antify-linux"
ARCH="$(uname -m)"
TAR_NAME="antify-linux-${ARCH}.tar.gz"
APPIMAGE_NAME="Antify-${ARCH}.AppImage"
STAGE="out/.pkg-stage"
APPDIR="out/.Antify.AppDir"

if [ ! -x "$SRC/antify" ]; then
  echo "error: $SRC/antify not found. Run bash app/bloodify/build-linux.sh first." >&2
  exit 1
fi

rm -rf "$STAGE" "$APPDIR"
mkdir -p "$STAGE/antify/scripts" "$STAGE/antify/fonts" "$STAGE/antify/agent-workspace/taste"

echo "==> Staging clean portable tarball..."
cp "$SRC/antify" "$STAGE/antify/antify"
chmod +x "$STAGE/antify/antify"
cp "$SRC/fonts/"* "$STAGE/antify/fonts/"
cp "$SRC/NOTICES.txt" "$STAGE/antify/NOTICES.txt"
[ -f "$SRC/antify.png" ] && cp "$SRC/antify.png" "$STAGE/antify/antify.png"
[ -f "$SRC/antify.desktop" ] && cp "$SRC/antify.desktop" "$STAGE/antify/antify.desktop"
cp "$SRC/scripts/"* "$STAGE/antify/scripts/"
chmod +x "$STAGE/antify/scripts/"*

# Bundle libwgpu_native.so so other Linux systems don't need /usr/local/lib/libwgpu_native.so installed.
WGPU_SO="$(ldd "$SRC/antify" | awk '/libwgpu_native\.so/ {print $3; exit}')"
if [ -n "$WGPU_SO" ] && [ -f "$WGPU_SO" ]; then
  mkdir -p "$STAGE/antify/lib"
  cp -L "$WGPU_SO" "$STAGE/antify/lib/libwgpu_native.so"
  echo "  bundled: $WGPU_SO -> lib/libwgpu_native.so"
fi

# Clean agent-workspace (docs + MIT skills + header-only plays.tsv; NO user audio or session markers).
for f in AGENTS.md SKILL.md README.md; do
  [ -f "agent-workspace/$f" ] && cp "agent-workspace/$f" "$STAGE/antify/agent-workspace/$f"
done
[ -d "agent-workspace/.agents" ] && cp -r "agent-workspace/.agents" "$STAGE/antify/agent-workspace/.agents"
[ -d "agent-workspace/skills" ] && cp -r "agent-workspace/skills" "$STAGE/antify/agent-workspace/skills"
mkdir -p "$STAGE/antify/agent-workspace/library" "$STAGE/antify/agent-workspace/taste/playlists"
printf 'plays\tskips\tlast_played_epoch\tartist\ttitle\turi\n' > "$STAGE/antify/agent-workspace/taste/plays.tsv"
if [ -f "agent-workspace/taste/profile.md" ]; then
  cp "agent-workspace/taste/profile.md" "$STAGE/antify/agent-workspace/taste/profile.md"
fi
if [ -f "agent-workspace/taste/feedback.md" ]; then
  cp "agent-workspace/taste/feedback.md" "$STAGE/antify/agent-workspace/taste/feedback.md"
fi

cat > "$STAGE/antify/install-bin.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PREFIX="${ANTIFY_PREFIX:-$HOME/.local}"
DEST="$PREFIX/share/antify"
BIN="$PREFIX/bin"
APPS="$PREFIX/share/applications"
ICON="$PREFIX/share/icons/hicolor/512x512/apps"

mkdir -p "$DEST" "$BIN" "$APPS" "$ICON"
rm -rf "$DEST/fonts" "$DEST/scripts" "$DEST/lib"
cp "$HERE/antify" "$DEST/antify"
chmod +x "$DEST/antify"
cp -r "$HERE/fonts" "$DEST/fonts"
cp -r "$HERE/scripts" "$DEST/scripts"
chmod +x "$DEST/scripts/"*
[ -d "$HERE/lib" ] && cp -r "$HERE/lib" "$DEST/lib"
cp "$HERE/NOTICES.txt" "$DEST/NOTICES.txt"
# Preserve any existing user agent-workspace (taste/plays/library) when upgrading.
if [ ! -d "$DEST/agent-workspace" ]; then
  cp -r "$HERE/agent-workspace" "$DEST/agent-workspace"
fi
if [ -d "$DEST/lib" ]; then
  cat > "$BIN/antify" <<WRAP
#!/bin/sh
export LD_LIBRARY_PATH="$DEST/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
exec "$DEST/antify" "\$@"
WRAP
  chmod +x "$BIN/antify"
else
  ln -sf "$DEST/antify" "$BIN/antify"
fi
[ -f "$HERE/antify.desktop" ] && cp "$HERE/antify.desktop" "$APPS/antify.desktop"
[ -f "$HERE/antify.png" ] && cp "$HERE/antify.png" "$ICON/antify.png"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APPS" >/dev/null 2>&1 || true
fi
echo "antify installed to $BIN/antify (data: $DEST)"
EOF
chmod +x "$STAGE/antify/install-bin.sh"

tar -C "$STAGE" -czf "out/$TAR_NAME" antify
echo "ok: out/$TAR_NAME ($(du -sh "out/$TAR_NAME" | cut -f1))"

echo "==> Staging AppDir for $APPIMAGE_NAME..."
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/lib" "$APPDIR/usr/share/antify"
cp "$STAGE/antify/antify" "$APPDIR/usr/bin/antify"
chmod +x "$APPDIR/usr/bin/antify"
[ -d "$STAGE/antify/lib" ] && cp -r "$STAGE/antify/lib/"* "$APPDIR/usr/lib/"
cp -r "$STAGE/antify/fonts" "$APPDIR/usr/share/antify/fonts"
cp -r "$STAGE/antify/scripts" "$APPDIR/usr/share/antify/scripts"
cp -r "$STAGE/antify/agent-workspace" "$APPDIR/usr/share/antify/agent-workspace"
cp "$STAGE/antify/NOTICES.txt" "$APPDIR/usr/share/antify/NOTICES.txt"
cp "$STAGE/antify/antify.desktop" "$APPDIR/antify.desktop"
cp "$STAGE/antify/antify.png" "$APPDIR/antify.png"
ln -sf "antify.png" "$APPDIR/.DirIcon"

cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
export PATH="$HERE/usr/bin:$HOME/.local/bin:$PATH"
if [ -d "$HERE/usr/lib" ]; then
  export LD_LIBRARY_PATH="$HERE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
# Copy default clean agent-workspace into XDG data on first launch so `agy` can write taste/library.
WS_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/antify/agent-workspace"
if [ -z "${ANTIFY_AGENT_WORKSPACE:-}" ]; then
  if [ ! -d "$WS_HOME" ] && [ -d "$HERE/usr/share/antify/agent-workspace" ]; then
    mkdir -p "$(dirname "$WS_HOME")"
    cp -r "$HERE/usr/share/antify/agent-workspace" "$WS_HOME"
    chmod -R u+w "$WS_HOME" 2>/dev/null || true
  fi
  export ANTIFY_AGENT_WORKSPACE="$WS_HOME"
fi
export ANTIFY_BRIDGE="${ANTIFY_BRIDGE:-$HERE/usr/share/antify/scripts/antify-ask.sh}"
exec "$HERE/usr/bin/antify" "$@"
EOF
chmod +x "$APPDIR/AppRun"

APPIMAGETOOL=""
if command -v appimagetool >/dev/null 2>&1; then
  APPIMAGETOOL="$(command -v appimagetool)"
elif [ -x "/tmp/appimagetool-${ARCH}.AppImage" ]; then
  APPIMAGETOOL="/tmp/appimagetool-${ARCH}.AppImage"
else
  echo "==> Downloading appimagetool-${ARCH}.AppImage to /tmp..."
  URL="https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-${ARCH}.AppImage"
  curl -fL --retry 3 -o "/tmp/appimagetool-${ARCH}.AppImage" "$URL"
  chmod +x "/tmp/appimagetool-${ARCH}.AppImage"
  APPIMAGETOOL="/tmp/appimagetool-${ARCH}.AppImage"
fi

echo "==> Building out/$APPIMAGE_NAME..."
ARCH="$ARCH" "$APPIMAGETOOL" --appimage-extract-and-run "$APPDIR" "out/$APPIMAGE_NAME"
chmod +x "out/$APPIMAGE_NAME"
rm -rf "$STAGE" "$APPDIR"
echo "ok: out/$APPIMAGE_NAME ($(du -sh "out/$APPIMAGE_NAME" | cut -f1))"
