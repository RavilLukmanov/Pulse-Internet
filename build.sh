#!/bin/sh
set -eu
cd "$(dirname "$0")"
d="dist/Pulse Internet.app/Contents"
mkdir -p "$d/MacOS" "$d/Resources"
cp windows/cases.json "$d/Resources/"
cat > "$d/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PulseInternet</string>
<key>CFBundleIdentifier</key><string>local.pulseinternet.beta</string>
<key>CFBundleName</key><string>Pulse Internet</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>0.4</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
swiftc -parse-as-library -target arm64-apple-macosx13.0 -O Pulse.swift Probes.swift Daily.swift Diagnosis.swift History.swift -o "$d/MacOS/PulseInternet"
codesign --force --sign - "$d/.."
codesign --verify --strict "$d/.."
