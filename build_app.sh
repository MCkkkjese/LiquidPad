#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="LiquidPad"
FINAL_BUNDLE="$PROJECT_DIR/$APP_NAME.app"
# 桌面若由 iCloud 同步，系統會替 .app 加上 Finder 屬性而使簽章失敗，所以先在暫存目錄打包與簽章。
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
APP_BUNDLE="$STAGE_DIR/$APP_NAME.app"
BUILD_DIR="$PROJECT_DIR/build"

echo "🔨 Compiling $APP_NAME with swiftc (arm64-apple-macosx26.0, Swift 6)..."
mkdir -p "$BUILD_DIR"

SDK_PATH="$(xcrun --show-sdk-path)"
SWIFT_FILES=()
while IFS= read -r file; do SWIFT_FILES+=("$file"); done < <(find "$PROJECT_DIR/Sources/LiquidPad" -name '*.swift' | sort)

swiftc \
    -O \
    -swift-version 6 \
    -target arm64-apple-macosx26.0 \
    -sdk "$SDK_PATH" \
    -parse-as-library \
    -framework AppKit \
    -framework SwiftUI \
    -framework ApplicationServices \
    "${SWIFT_FILES[@]}" \
    -o "$BUILD_DIR/$APP_NAME"

echo "📦 Packaging $APP_BUNDLE..."
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_TW</string>
    <key>CFBundleExecutable</key>
    <string>LiquidPad</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.liquidpad.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LiquidPad</string>
    <key>CFBundleDisplayName</key>
    <string>LiquidPad</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.1</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "✍️ Signing $APP_BUNDLE (ad-hoc)..."
codesign --force --deep --sign - "$APP_BUNDLE"

codesign --verify --strict "$APP_BUNDLE"

rm -rf "$FINAL_BUNDLE"
ditto "$APP_BUNDLE" "$FINAL_BUNDLE"

echo "✅ Done! App created at: $FINAL_BUNDLE"
