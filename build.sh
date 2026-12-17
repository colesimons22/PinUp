#!/bin/bash
# Builds PinBar, installs it in ~/Applications and (re)starts it.
#   ./build.sh            the glass panel
#   ./build.sh classic    the original simple menu
set -euo pipefail
cd "$(dirname "$0")"
app="$HOME/Applications/PinBar.app"
sources=(main.swift Panel.swift Library.swift Views.swift)
if [[ "${1:-}" == classic ]]; then sources=(classic/main.swift); fi

mkdir -p build
swiftc -O -target "$(uname -m)-apple-macosx26.0" "${sources[@]}" -o build/PinBar

pkill -x PinBar && sleep 1 || true
mkdir -p "$app/Contents/MacOS"
cp build/PinBar "$app/Contents/MacOS/PinBar"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
open -g "$app"
echo "Installed and started $app"
