#!/bin/zsh
# Builds LidAwake.app into ./build (ad-hoc signed, Apple Silicon).
set -euo pipefail
cd "${0:A:h}"

swift build -c release --arch arm64
bin="$(swift build -c release --arch arm64 --show-bin-path)"

app=build/LidAwake.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/LidAwake" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
