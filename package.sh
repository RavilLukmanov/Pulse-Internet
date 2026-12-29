#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ "${1:-}" != "--built" ]; then sh build.sh; fi
a="dist/Pulse Internet.app"
d="dist/Pulse-Internet-0.4-arm64.dmg"
"$a/Contents/MacOS/PulseInternet" --isolated --test
hdiutil create -quiet -volname "Pulse Internet" -srcfolder "$a" -srcfolder Beta-RU.txt -format UDZO "$d"
codesign -s - "$d"
codesign --verify --strict "$d"
hdiutil verify "$d" -quiet
