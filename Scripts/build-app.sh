#!/bin/bash
# Builds NotchGroove.app and NotchGroove.dmg, then copies the disk image to the website.
set -euo pipefail
export TMPDIR="/tmp"
export CLANG_MODULE_CACHE_PATH="/tmp/clang-module-cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH" /tmp/swift-module-cache

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="NotchGroove"
BUILD="$ROOT/build"
APP="$BUILD/$APP_NAME.app"
DMG="$BUILD/$APP_NAME.dmg"
VERSION="1.4.0"

echo "==> Building release binary ($VERSION)"
mkdir -p "$ROOT/.build/release"
swiftc -O -module-cache-path /tmp/swift-module-cache -target arm64-apple-macosx14.0 \
  "$ROOT/Sources/Needle"/*.swift \
  -framework AppKit -framework SwiftUI -framework AVFoundation \
  -framework CoreAudio -framework CoreLocation -framework EventKit \
  -framework IOBluetooth -framework QuartzCore -framework ScreenCaptureKit \
  -framework Accelerate -framework Vision -framework IOKit \
  -framework UserNotifications -framework ServiceManagement \
  -o "$ROOT/.build/release/$APP_NAME"

echo "==> Assembling $APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/release/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> Drawing the icon"
mkdir -p "$BUILD/icon"
swift "$ROOT/Tools/MakeIcon.swift" "$BUILD/icon/$APP_NAME-1024.png" >/dev/null
python3 - "$BUILD/icon/$APP_NAME-1024.png" "$APP/Contents/Resources/$APP_NAME.icns" <<'PY'
import struct, sys
png_path, icns_path = sys.argv[1], sys.argv[2]
with open(png_path, "rb") as f:
    png_data = f.read()
chunk = b"ic10" + struct.pack(">I", 8 + len(png_data)) + png_data
icns = b"icns" + struct.pack(">I", 8 + len(chunk)) + chunk
with open(icns_path, "wb") as f:
    f.write(icns)
PY

echo "==> Signing (ad hoc)"
codesign --force --deep --sign - "$APP"
codesign --verify --verbose=1 "$APP" 2>&1 | tail -2

echo "==> Building the disk image"
rm -rf "$BUILD/dmg" "$DMG"
mkdir -p "$BUILD/dmg"
cp -R "$APP" "$BUILD/dmg/"
ln -s /Applications "$BUILD/dmg/Applications"
# A quiet background and a fixed window layout, the way Mac apps ship.
mkdir -p "$BUILD/dmg/.background"
cat > "$BUILD/dmg/Read Me.txt" <<'TXT'
NotchGroove — a record player for your Mac.

Drag NotchGroove onto the Applications folder beside it.
Then open NotchGroove from Applications. It lives in your menu bar
and hangs from your notch, connected to Apple Music or Spotify.

Need help? Settings › General › Check for updates.
TXT

hdiutil create -volname "NotchGroove" -srcfolder "$BUILD/dmg" -ov -format UDZO -quiet "$DMG"
rm -rf "$BUILD/dmg"

echo "==> Shipping the disk image with the website"
mkdir -p "$ROOT/web/download"
rm -f "$ROOT/web/download/Needle.dmg"
cp "$DMG" "$ROOT/web/download/NotchGroove.dmg"

echo
echo "App: $APP"
echo "DMG: $DMG ($(du -h "$DMG" | cut -f1))"
echo "Web: $ROOT/web/download/NotchGroove.dmg"
