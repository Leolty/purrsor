#!/bin/bash
# Redraws every picture in the project with its own renderer. Needs a GPU, and ffmpeg for the README animation.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swift build -c release --product catshot
catshot="$(swift build -c release --product catshot --show-bin-path)/catshot"

"$catshot" icon "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o App/AppIcon.icns
cp "$work/AppIcon.iconset/icon_128x128@2x.png" docs/icon.png

"$catshot" backdrop "$work/backdrop"
sips -s dpiWidth 144 -s dpiHeight 144 "$work/backdrop/background@2x.png" >/dev/null
tiffutil -cathidpicheck "$work/backdrop/background.png" "$work/backdrop/background@2x.png" -out App/dmg-background.tiff

if command -v "${FFMPEG:-ffmpeg}" >/dev/null; then
    "$catshot" film "$work/film"
    "${FFMPEG:-ffmpeg}" -v error -y -framerate 30 -i "$work/film/%04d.png" -c:v libwebp_anim -q:v 80 -compression_level 6 -loop 0 -an docs/cat.webp
else
    echo "ffmpeg is not installed, so the README animation was not redrawn."
fi
