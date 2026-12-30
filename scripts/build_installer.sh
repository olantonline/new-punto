#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NewPunto"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
DMG_STAGING="$BUILD_DIR/dmg_staging"

"$ROOT_DIR/scripts/build_app.sh"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_BUNDLE/Contents/Info.plist")"
BUILD_NUM="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP_BUNDLE/Contents/Info.plist")"
RELEASE_DATE="$(/usr/libexec/PlistBuddy -c "Print :NewPuntoBuildDate" "$APP_BUNDLE/Contents/Info.plist")"
RELEASE_BASE="https://github.com/olantonline/new-punto/releases/download/v$VERSION"

DMG_NAME="$APP_NAME-$VERSION.dmg"
PKG_NAME="$APP_NAME-$VERSION.pkg"
DMG_PATH="$BUILD_DIR/$DMG_NAME"
PKG_PATH="$BUILD_DIR/$PKG_NAME"
PKG_ROOT="$BUILD_DIR/pkg_root"

# 1. Create DMG (drag-to-Applications)
echo "Creating DMG installer ($DMG_NAME)..."
rm -rf "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

cat > "$DMG_STAGING/Как установить.txt" << 'EOF'
Установка NewPunto на Mac:
1. Перетащите NewPunto.app в папку Applications (Программы).
2. Откройте NewPunto из папки «Программы».
3. Если macOS предупредит о неизвестном разработчике (локальная подпись):
   откройте Системные настройки → Конфиденциальность и безопасность → «Открыть в любом случае».
4. Выдайте разрешение «Универсальный доступ», чтобы программа могла отслеживать ввод и переключать раскладку.
EOF

hdiutil create \
    -volname "$APP_NAME $VERSION" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$DMG_STAGING"

# 2. Create PKG installer (installs into /Applications/NewPunto.app)
echo "Creating PKG installer ($PKG_NAME)..."
rm -rf "$PKG_ROOT" "$PKG_PATH"
mkdir -p "$PKG_ROOT/Applications"
cp -R "$APP_BUNDLE" "$PKG_ROOT/Applications/"

pkgbuild \
    --root "$PKG_ROOT" \
    --identifier "com.newpunto.app" \
    --version "$VERSION" \
    --install-location "/" \
    "$PKG_PATH"

rm -rf "$PKG_ROOT"

# 3. Stage installers and manifest in ignored build/. Publish assets before updating releases/latest.json.

DMG_SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
PKG_SHA256="$(shasum -a 256 "$PKG_PATH" | awk '{print $1}')"

cat > "$BUILD_DIR/latest.json" << EOF
{
  "version": "$VERSION",
  "build": $BUILD_NUM,
  "releaseDate": "$RELEASE_DATE",
  "dmgURL": "$RELEASE_BASE/$DMG_NAME",
  "pkgURL": "$RELEASE_BASE/$PKG_NAME",
  "sha256": "$PKG_SHA256",
  "pkgSHA256": "$PKG_SHA256",
  "dmgSHA256": "$DMG_SHA256",
  "notes": "Универсальная сборка (Apple Silicon + Intel), интерактивная инструкция, ИИ-ассистент с голосовым вводом, быстрое дообучение по правой кнопке мыши и еженедельная проверка обновлений."
}
EOF

# Remove intermediate build/NewPunto.app so LaunchServices never sees duplicate copies
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP_BUNDLE" 2>/dev/null || true
rm -rf "$APP_BUNDLE"

echo ""
echo "Installers staged in build/. Publish them to GitHub Releases, then update releases/latest.json (see releases/README.md):"
ls -lh "$DMG_PATH" "$PKG_PATH" "$BUILD_DIR/latest.json"
