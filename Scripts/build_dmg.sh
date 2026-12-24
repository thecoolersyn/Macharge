#!/bin/bash
# Builds a drag-to-Applications DMG from the signed app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

./Scripts/build_app.sh

APP="build/MacPowerFlow.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/MacPowerFlow-${VERSION}.dmg"
STAGING="$(mktemp -d "${TMPDIR:-/tmp}/macharge-dmg.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT

ditto "$APP" "$STAGING/MacPowerFlow.app"
ln -s /Applications "$STAGING/Applications"

cat > "$STAGING/README.txt" <<'TXT'
MacPowerFlow
============

Requirements: macOS 14 or later, Apple Silicon Mac (built and tested on MacBook Pro Mac14,7, M2).

Install: drag MacPowerFlow.app onto the Applications folder, then open it from Applications.

This release is ad-hoc signed, not notarized with an Apple Developer ID. If macOS Gatekeeper
blocks the first launch, right-click (Control-click) MacPowerFlow.app and choose Open.

Optional root helper: click "Install Helper..." in the app (Thermal tab for fan control or
Battery tab > Adapter Isolation) to enable SMC CHIE adapter isolation, lid-closed low-power
awake, and manual fan control. macOS asks for an administrator password once.
TXT

hdiutil create \
    -volname "MacPowerFlow ${VERSION}" \
    -srcfolder "$STAGING" \
    -ov \
    -format UDZO \
    "$DMG"

hdiutil verify "$DMG"
shasum -a 256 "$DMG" | tee "$DMG.sha256"
echo "Built $DMG"
