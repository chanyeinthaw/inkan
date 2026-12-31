#!/usr/bin/env bash
# Renders src/assets/seal.svg to seal.webp, the mask that draws every impression. Needs chromium and ImageMagick.
set -euo pipefail
cd "$(dirname "$0")/../src/assets"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
chromium --headless=new --disable-gpu --user-data-dir="$work/profile" --hide-scrollbars \
  --default-background-color=00000000 --window-size=1200,1200 --screenshot="$work/seal.png" "file://$PWD/seal.svg"
magick "$work/seal.png" -resize 800x800 -define webp:alpha-quality=35 -quality 30 seal.webp
