#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NewPunto"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

if [[ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    echo "Generating AppIcon.icns..."
    swift "$ROOT_DIR/scripts/generate_icon.swift" /tmp/NewPunto.iconset
    iconutil -c icns /tmp/NewPunto.iconset -o "$ROOT_DIR/Resources/AppIcon.icns"
    rm -rf /tmp/NewPunto.iconset
fi

echo "Building $APP_NAME (universal release: arm64 + x86_64)..."
if swift build -c release --arch arm64 --arch x86_64 --product "$APP_NAME"; then
    BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"
else
    echo "Universal build unavailable, falling back to host architecture..."
    swift build -c release --product "$APP_NAME"
    BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
if [[ -f "$ROOT_DIR/Resources/NewPunto-Guide.mp4" ]]; then
    cp "$ROOT_DIR/Resources/NewPunto-Guide.mp4" "$RESOURCES_DIR/NewPunto-Guide.mp4"
fi

# Stamp exact build date/time into Info.plist (ISO-8601)
BUILD_DATE="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
/usr/libexec/PlistBuddy -c "Set :NewPuntoBuildDate $BUILD_DATE" "$CONTENTS_DIR/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :NewPuntoBuildDate string $BUILD_DATE" "$CONTENTS_DIR/Info.plist"

# Ad-hoc codesign so macOS Accessibility permissions track the bundle consistently
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Built: $APP_BUNDLE (BuildDate=$BUILD_DATE)"
file "$MACOS_DIR/$APP_NAME"
