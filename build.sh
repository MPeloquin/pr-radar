#!/bin/bash
# Builds "PR radar.app" into build/. With "install", copies it to ~/Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"
APP="build/PR radar.app"
rm -rf "$APP" build/icon
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon/AppIcon.iconset

swiftc -O -swift-version 5 -target arm64-apple-macos13 Sources/*.swift -o "$APP/Contents/MacOS/PRRadar"
cp Resources/index.html /System/Library/Sounds/Glass.aiff "$APP/Contents/Resources/"

swift scripts/make-icon.swift build/icon/icon_1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon/icon_1024.png --out "build/icon/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon/icon_1024.png --out "build/icon/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/icon/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>PR radar</string>
  <key>CFBundleDisplayName</key><string>PR radar</string>
  <key>CFBundleIdentifier</key><string>local.prradar</string>
  <key>CFBundleExecutable</key><string>PRRadar</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>local.prradar</string>
    <key>CFBundleURLSchemes</key><array><string>prradar</string></array>
  </dict></array>
</dict></plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x PRRadar && sleep 1 || true
  rm -rf "$HOME/Applications/PR radar.app"
  cp -R "$APP" "$HOME/Applications/"
  open "$HOME/Applications/PR radar.app"
  echo "Installed to ~/Applications/PR radar.app"
fi
