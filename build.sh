#!/bin/bash
set -e

APP="Scratchpad"
BUILD="build"
APP_DIR="$BUILD/$APP.app/Contents"

rm -rf "$BUILD"
mkdir -p "$APP_DIR/MacOS" "$APP_DIR/Resources"

echo "Compiling..."
swiftc Sources/*.swift \
    -o "$APP_DIR/MacOS/$APP" \
    -framework AppKit \
    -framework Carbon \
    -O \
    -warnings-as-errors \
    2>&1

cp Resources/Info.plist "$APP_DIR/Info.plist"

echo "Done → $BUILD/$APP.app"
echo "Launch: open $BUILD/$APP.app"
