#!/bin/bash
# Build LivingMac via SPM, bundle into LivingMac.app, optionally launch.
#
# Usage:
#   scripts/make-app.sh         build + bundle, do not launch
#   scripts/make-app.sh run     build + bundle + open the app
#   scripts/make-app.sh release build a release-mode bundle
set -e

cd "$(dirname "$0")/.."

CONFIG="debug"
[[ "$*" == *"release"* ]] && CONFIG="release"

echo "==> swift build ($CONFIG)"
if [ "$CONFIG" = "release" ]; then
  swift build -c release
  BIN=".build/release/LivingMac"
else
  swift build
  BIN=".build/debug/LivingMac"
fi

APP_DIR="LivingMac.app"
echo "==> bundling $BIN -> $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN" "$APP_DIR/Contents/MacOS/LivingMac"

if [ -f Resources/Info.plist ]; then
  cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"
else
  echo "WARN: Resources/Info.plist missing; URL scheme will not register."
fi

# Copy any other resources Lane D shipped
if [ -d Resources ]; then
  cp -R Resources/. "$APP_DIR/Contents/Resources/" 2>/dev/null || true
fi

echo "==> built: $APP_DIR"

if [[ "$*" == *"run"* ]]; then
  pkill -f "$APP_DIR/Contents/MacOS/LivingMac" 2>/dev/null || true
  open "./$APP_DIR"
  echo "==> launched"
fi
