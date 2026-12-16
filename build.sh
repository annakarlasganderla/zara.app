#!/bin/bash
# Compila a Zara como um app de Mac (Zara.app). Precisa das Command Line Tools:
#   xcode-select --install
set -e
cd "$(dirname "$0")"
APP="Zara.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O src/*.swift -o "$APP/Contents/MacOS/Zara" -framework AppKit -framework SwiftUI -framework ServiceManagement
cp assets/zara_spritesheet.png assets/zara_spritesheet.json "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
echo "Pronto! Para abrir:  open $APP"
