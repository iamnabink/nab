#!/bin/bash
# Builds, signs and notarizes dist/Nab-<version>.zip. It doesn't publish anything.
# Only the zip is left in dist, so Spotlight doesn't list a second Nab.
#
# Needs a "Developer ID Application" certificate, and Apple sign-in saved once with:
#   xcrun notarytool store-credentials nab-notary
# Or set APPLE_ID, APPLE_APP_PASSWORD and TEAM_ID in the environment instead.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -n "${APPLE_APP_PASSWORD:-}" ]; then
    auth=(--apple-id "$APPLE_ID" --password "$APPLE_APP_PASSWORD" --team-id "$TEAM_ID")
else
    auth=(--keychain-profile "${NOTARY_PROFILE:-nab-notary}")
fi
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
app=dist/Nab.app
zip="dist/Nab-$version.zip"

UNIVERSAL=1 SIGN_ID="${SIGN_ID:-Developer ID Application}" scripts/build-app.sh
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" "${auth[@]}" --wait --timeout 8m
xcrun stapler staple "$app"
# Zip again so the download carries Apple's ticket and opens offline too.
ditto -c -k --keepParent "$app" "$zip"
spctl --assess --type execute --verbose "$app"
shasum -a 256 "$zip"
rm -rf "$app"
