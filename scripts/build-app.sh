#!/bin/bash
# Builds dist/Nab.app. Set SIGN_ID to a certificate name to sign with it; the default is a local signature.
# Set UNIVERSAL=1 to build for both Apple silicon and Intel Macs.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=(-c release)
if [ -n "${UNIVERSAL:-}" ]; then flags+=(--arch arm64 --arch x86_64); fi
swift build "${flags[@]}" --product Nab
app=dist/Nab.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "${flags[@]}" --show-bin-path)/Nab" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/Nab.icns "$app/Contents/Resources/"
if [ -n "${SIGN_ID:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$app"
else
    codesign --force --options runtime --sign - "$app"
fi
codesign --verify --strict "$app"
echo "Built $app"
