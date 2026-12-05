#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_OUT="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_OUT/Switch AI Pro.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
ICONSET_DIR="$BUILD_OUT/AppIcon.iconset"

echo "1/4 Compiling SwitchAIPro (Release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/SwitchAIPro"

echo "2/4 Generating Liquid Glass AppIcon.icns..."
mkdir -p "$BUILD_OUT" "$MACOS_DIR" "$RES_DIR"
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "3/4 Assembling Switch AI Pro.app bundle..."
cp "$BIN_PATH" "$MACOS_DIR/SwitchAIPro"
chmod +x "$MACOS_DIR/SwitchAIPro"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>Switch AI Pro</string>
    <key>CFBundleExecutable</key>
    <string>SwitchAIPro</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.switchaipro.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Switch AI Pro</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "4/4 Ad-hoc signing bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Done! App bundle ready at: $APP_BUNDLE"
