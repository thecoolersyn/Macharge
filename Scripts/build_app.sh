#!/bin/bash
# Builds a self-contained, ad-hoc signed MacPowerFlow.app in build/.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Macharge
swift build -c release --product macharge-helper
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/MacPowerFlow.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/Macharge" "$APP/Contents/MacOS/MacPowerFlow"
cp "$BIN_DIR/macharge-helper" "$APP/Contents/Resources/macharge-helper"
cp Scripts/helper.sh "$APP/Contents/Resources/helper.sh"
chmod 755 "$APP/Contents/MacOS/MacPowerFlow" "$APP/Contents/Resources/macharge-helper" "$APP/Contents/Resources/helper.sh"

# Optional bundle icon generated for the project (kept in .freemilk/icon.png).
ICON_SRC=".freemilk/icon.png"
if [[ -f "$ICON_SRC" ]]; then
    ICONSET_DIR="$(mktemp -d "${TMPDIR:-/tmp}/macpowerflow-icon.XXXXXX")"
    ICONSET="$ICONSET_DIR/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$ICON_SRC" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z "$double" "$double" "$ICON_SRC" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
    rm -rf "$ICONSET_DIR"
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>MacPowerFlow</string>
    <key>CFBundleExecutable</key>
    <string>MacPowerFlow</string>
    <key>CFBundleIdentifier</key>
    <string>com.macharge.macpowerflow</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MacPowerFlow</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Research prototype for Apple Silicon power-path telemetry and verified controls.</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP/Contents/PkgInfo"
codesign --force --deep --sign - "$APP" >/dev/null
codesign --verify --deep --strict "$APP"
echo "Built $APP"
