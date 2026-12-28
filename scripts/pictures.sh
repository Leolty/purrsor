#!/bin/bash
# Redraws every picture in the project with its own renderer, and tells the project page what the cat looks like now.
# Needs a GPU, and cwebp and webpmux for most pictures: brew install webp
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

"$catshot" gallery "$work/gallery"
mkdir -p docs/pictures
cp "$work/gallery/card.png" docs/page/card.png
cp "$work/gallery/"{dot,target,beam,arrow,download,play}.png docs/pictures/

if ! command -v cwebp >/dev/null || ! command -v webpmux >/dev/null; then
    echo "cwebp and webpmux are not installed, so most pictures were not redrawn."
    exit
fi
# The app's own window, off the screen. The picture has the colors of the display, which others don't have.
swift build --product Purrsor
CAT_PAGES="$work" CAT_CHANGED=1 "$(swift build --product Purrsor --show-bin-path)/Purrsor"
for page in look:window playground:playground; do
    sips --matchTo "/System/Library/ColorSync/Profiles/sRGB Profile.icc" "$work/page-${page%:*}.png" --out "$work/window.png" >/dev/null
    cwebp -quiet -q 88 -m 6 -sharp_yuv "$work/window.png" -o "docs/pictures/${page#*:}.webp"
done
"$catshot" web docs/page/data.js

# Puts together what catshot wrote: reel <folder> <quality> <result>
reel() {
    cut -d ' ' -f 1 "$1/frames.txt" | xargs -P 8 -I % cwebp -quiet -q "$2" -m 6 -sharp_yuv "$1/%.png" -o "$1/%.webp"
    local frames=()
    while read -r name place; do frames+=(-frame "$1/$name.webp" "$place"); done < "$1/frames.txt"
    webpmux "${frames[@]}" -loop 0 -o "$3" 2>/dev/null
}
cwebp -quiet -q 90 -m 6 -sharp_yuv "$work/gallery/looks.png" -o docs/pictures/looks.webp
for trick in "$work"/gallery/tricks/*; do reel "$trick" 72 "docs/pictures/$(basename "$trick").webp"; done
"$catshot" banner "$work/banner"
reel "$work/banner/light" 70 docs/pictures/banner.webp
reel "$work/banner/dark" 70 docs/pictures/banner-dark.webp
