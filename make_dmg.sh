#!/bin/bash
# 編譯 App 並打包成可拖曳安裝的 DMG，版本號取自 App 的 Info.plist。
set -euo pipefail

cd "$(dirname "$0")"
./build_app.sh

VERSION="$(plutil -extract CFBundleShortVersionString raw LiquidPad.app/Contents/Info.plist)"
DMG="build/LiquidPad-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

ditto --norsrc --noextattr LiquidPad.app "$STAGE/LiquidPad.app"
codesign --verify --strict "$STAGE/LiquidPad.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname LiquidPad -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
echo "✅ $DMG"
