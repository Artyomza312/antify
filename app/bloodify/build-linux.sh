#!/bin/bash
# Builds out/antify-linux/: release binary, fonts, license notices, and optional icon/desktop files.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [ -f env-linux.sh ]; then
  # shellcheck disable=SC1091
  source env-linux.sh
else
  export PATH="$HOME/.blood/bin:$PATH"
fi

new="out/.antify-linux"
out="out/antify-linux"
old="out/.antify-linux.old"
cleanup() {
  rm -rf "$new" "$old"
}
trap cleanup EXIT

rm -rf "$new" "$old"
mkdir -p "$new/fonts"

echo "Building bloodify.main (release) -> antify..."
blood build --release bloodify.main -o "$new/antify"

echo "Copying fonts..."
cp app/bloodify/fonts/*.ttf app/bloodify/fonts/*.txt "$new/fonts/"

echo "Building NOTICES.txt..."
{
  cat NOTICE
  for f in LICENSE librespot/NOTICE vorbis/NOTICE app/bloodify/NOTICE app/bloodify/fonts/*-OFL.txt licenses/*; do
    printf '\n\n======== %s ========\n\n' "$f"
    cat "$f"
  done
} > "$new/NOTICES.txt"

if [ -f packaging/antify.png ]; then
  cp packaging/antify.png "$new/antify.png"
elif [ -f packaging/bloodify.png ]; then
  cp packaging/bloodify.png "$new/antify.png"
else
  echo "warning: packaging/antify.png not found; omitting antify.png" >&2
fi

if [ -f packaging/antify.desktop ]; then
  cp packaging/antify.desktop "$new/antify.desktop"
else
  echo "warning: packaging/antify.desktop not found; omitting antify.desktop" >&2
fi

if [ -f scripts/antify-ask.sh ]; then
  mkdir -p "$new/scripts"
  cp scripts/antify-ask.sh "$new/scripts/antify-ask.sh"
  chmod +x "$new/scripts/antify-ask.sh"
fi
if [ -f scripts/antify-dl.py ]; then
  mkdir -p "$new/scripts"
  cp scripts/antify-dl.py "$new/scripts/antify-dl.py"
  chmod +x "$new/scripts/antify-dl.py"
fi
if [ -f scripts/antify-stream.py ]; then
  mkdir -p "$new/scripts"
  cp scripts/antify-stream.py "$new/scripts/antify-stream.py"
  chmod +x "$new/scripts/antify-stream.py"
fi

if [ -d "$out" ]; then
  mv "$out" "$old"
fi
mv "$new" "$out"
rm -rf "$old"

echo "$out  $(du -sh "$out" | cut -f1)"
