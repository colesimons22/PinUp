#!/bin/bash
# Builds Pin Up.
#   ./build.sh            install in ~/Applications and (re)start it
#   ./build.sh classic    the same, with the original simple menu
#   ./build.sh package    make "dist/Pin Up.dmg" to share with other people
set -euo pipefail
cd "$(dirname "$0")"
mode="${1:-install}"
sources=(main.swift Panel.swift Library.swift Views.swift Websites.swift)
archs=("$(uname -m)")
case "$mode" in
    install) ;;
    classic) sources=(classic/main.swift) ;;
    package) archs=(arm64 x86_64) ;;  # Apple silicon and Intel
    *) echo "Usage: ./build.sh [classic|package]" >&2; exit 1 ;;
esac

# Build the app in build/
app="build/Pin Up.app"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
for arch in "${archs[@]}"; do
    swiftc -O -target "$arch-apple-macosx26.0" "${sources[@]}" -o "build/PinUp-$arch"
done
lipo -create build/PinUp-* -output "$app/Contents/MacOS/PinUp"
cp Info.plist "$app/Contents/"
cp AppIcon.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"

if [[ "$mode" == package ]]; then
    mkdir -p build/dmg dist
    cp -R "$app" build/dmg/
    ln -s /Applications build/dmg/Applications
    cp "packaging/Read Me First.txt" build/dmg/
    hdiutil create -quiet -ov -format UDZO -volname "Pin Up" -srcfolder build/dmg "dist/Pin Up.dmg"
    echo "Made dist/Pin Up.dmg"
else
    installed="$HOME/Applications/Pin Up.app"
    pkill -x PinUp && sleep 1 || true
    mkdir -p "$HOME/Applications"
    rm -rf "$installed"
    cp -R "$app" "$installed"
    open -g "$installed"
    echo "Installed and started $installed"
fi
