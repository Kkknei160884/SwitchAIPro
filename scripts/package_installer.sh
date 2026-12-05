#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Switch AI Pro"
VERSION="1.0.0"
BUILD_APP="$ROOT_DIR/build/$APP_NAME.app"
DIST_DIR="$ROOT_DIR/dist"
STAGING_DIR="$DIST_DIR/dmg_staging"
DMG_PATH="$DIST_DIR/Switch-AI-Pro-${VERSION}-macOS.dmg"
PKG_PATH="$DIST_DIR/Switch-AI-Pro-${VERSION}-macOS.pkg"

# Ensure latest Release .app is built
"$ROOT_DIR/scripts/build_app.sh"

rm -rf "$STAGING_DIR" "$DMG_PATH" "$PKG_PATH"
mkdir -p "$STAGING_DIR" "$DIST_DIR"

echo "5/6 Creating Drag-to-Applications .dmg disk image..."
cp -R "$BUILD_APP" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$STAGING_DIR"

echo "6/6 Creating native macOS .pkg installer..."
pkgbuild \
    --component "$BUILD_APP" \
    --install-location "/Applications" \
    --identifier "com.switchaipro.macos.pkg" \
    --version "$VERSION" \
    "$PKG_PATH"

ls -lh "$DMG_PATH" "$PKG_PATH"
