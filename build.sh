#!/bin/bash
# Builds Ease.app into ./build. Pass --run to launch it afterwards.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP=build/Ease.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Ease "$APP/Contents/MacOS/Ease"
cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Ease</string>
  <key>CFBundleDisplayName</key><string>Ease</string>
  <key>CFBundleIdentifier</key><string>local.ease.breaks</string>
  <key>CFBundleExecutable</key><string>Ease</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null 2>&1
echo "Built $APP"

# Install to ~/Applications so Spotlight, Launchpad and "Open at login" find it.
pkill -x Ease 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Ease.app"
cp -R "$APP" "$HOME/Applications/Ease.app"
echo "Installed ~/Applications/Ease.app"

if [[ "${1:-}" == "--run" ]]; then
  open "$HOME/Applications/Ease.app"
fi
