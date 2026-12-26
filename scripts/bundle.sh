#!/bin/bash
# Builds ClutchFiles in release mode and installs it as ~/Applications/ClutchFiles.app.
# The build happens outside synced folders (OneDrive, Dropbox…), whose file attributes break code signing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="$HOME/Library/Caches/ClutchFiles-build"
APP="$HOME/Applications/ClutchFiles.app"

swift build -c release --package-path "$ROOT" --scratch-path "$SCRATCH"
BIN="$(swift build -c release --package-path "$ROOT" --scratch-path "$SCRATCH" --show-bin-path)/ClutchFiles"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ClutchFiles"

# App icon: Assets/AppIcon.png (1024 px, tile on Apple's grid), in every size macOS asks for.
ICON="$ROOT/Assets/AppIcon.png"
ICONSET="$SCRATCH/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size "$ICON" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$ICON" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>app.clutchfiles.ClutchFiles</string>
  <key>CFBundleName</key><string>ClutchFiles</string>
  <key>CFBundleExecutable</key><string>ClutchFiles</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
xattr -cr "$APP"
codesign --force --sign - "$APP"
echo "Installed $APP"
