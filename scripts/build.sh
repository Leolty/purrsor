#!/bin/bash
# Builds "build/Cat Cat Cursor.app".
#
#   scripts/build.sh          for this Mac
#   scripts/build.sh --dist   for every Mac, together with the disk image and the zip of a release
#
# The app is signed ad hoc unless SIGN_IDENTITY names a certificate. --dist uses dmgbuild (pip install dmgbuild) to arrange the disk image and makes a plain one without it.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(cat VERSION)"
app="build/Cat Cat Cursor.app"
archs=("$(uname -m)")
[[ "${1:-}" == --dist ]] && archs=(arm64 x86_64)

# Every architecture has a folder of its own, so they can be built side by side.
build() { swift build -c release --product CatCatCursor --triple "$1-apple-macosx14.0" --scratch-path ".build/$1" "${@:2}"; }
jobs=()
for arch in "${archs[@]}"; do build "$arch" & jobs+=($!); done
for job in "${jobs[@]}"; do wait "$job"; done
binaries=()
for arch in "${archs[@]}"; do binaries+=("$(build "$arch" --show-bin-path)/CatCatCursor"); done

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun lipo -create -output "$app/Contents/MacOS/CatCatCursor" "${binaries[@]}"
cp App/AppIcon.icns "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/"
cp App/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD 2>/dev/null || echo 1)" "$app/Contents/Info.plist"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
echo "$app $version ($(xcrun lipo -archs "$app/Contents/MacOS/CatCatCursor"))"
[[ "${1:-}" == --dist ]] || exit 0

rm -f build/CatCatCursor.dmg build/CatCatCursor.zip
ditto -c -k --keepParent "$app" build/CatCatCursor.zip
if command -v dmgbuild >/dev/null; then
    dmgbuild -s App/dmg.py "Cat Cat Cursor" build/CatCatCursor.dmg
else
    echo "dmgbuild is not installed, so the disk image will have no background picture."
    stage="$(mktemp -d)"
    cp -R "$app" "$stage/"
    ln -s /Applications "$stage/Applications"
    hdiutil create -quiet -volname "Cat Cat Cursor" -srcfolder "$stage" -format UDZO build/CatCatCursor.dmg
    rm -rf "$stage"
fi
(cd build && shasum -a 256 CatCatCursor.dmg CatCatCursor.zip | tee SHA256SUMS)
