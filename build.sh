#!/bin/sh
# Builds "build/Rivo Type.app".
set -e
cd "$(dirname "$0")"
swift build -c release
BIN=$(swift build -c release --show-bin-path)
APP="build/Rivo Type.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks"
cp "$BIN/RivoType" "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
cp -R "$BIN/llama.framework" "$APP/Contents/Frameworks/"
codesign --force --sign - "$APP/Contents/Frameworks/llama.framework"
codesign --force --sign - "$APP"
echo "Built $APP"
