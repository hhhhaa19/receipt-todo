#!/bin/bash
# Build ReceiptTodo.app into dist/ using only the Swift toolchain (no Xcode project needed).
set -euo pipefail
cd "$(dirname "$0")/.."

APP=dist/ReceiptTodo.app
swift build -c release
BIN="$(swift build -c release --show-bin-path)/ReceiptTodo"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ReceiptTodo"

# App icon, rendered by the app itself.
ICONSET="$(mktemp -d)/AppIcon.iconset"
"$BIN" --write-icon "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>ReceiptTodo</string>
  <key>CFBundleDisplayName</key><string>Receipt Todo 小票待办</string>
  <key>CFBundleIdentifier</key><string>local.receipttodo.app</string>
  <key>CFBundleExecutable</key><string>ReceiptTodo</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS will launch it and allow Launch at Login.
codesign --force --sign - "$APP"
echo "Built $APP"
