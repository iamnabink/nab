#!/bin/bash
# Builds dist/Nab.app. Set SIGN_ID to a certificate name to sign with it; the default is a local signature.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product Nab
app=dist/Nab.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Nab" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/Nab.icns "$app/Contents/Resources/"
codesign --force --options runtime --sign "${SIGN_ID:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
