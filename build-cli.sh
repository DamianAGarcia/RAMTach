#!/bin/zsh
# Builds the menu bar app (no widget) with only the Xcode Command Line Tools.
# The desktop widget needs full Xcode + a signing team: see README.
set -euo pipefail
cd "${0:A:h}"

APP="build/RAM Watch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -parse-as-library -O -swift-version 5 \
  -target "$(uname -m)-apple-macos15.0" -sdk "$(xcrun --show-sdk-path)" \
  App/*.swift Shared/*.swift -o "$APP/Contents/MacOS/RAMWatch"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>RAMWatch</string>
  <key>CFBundleIdentifier</key><string>com.yourname.ramwatch</string>
  <key>CFBundleName</key><string>RAM Watch</string>
  <key>CFBundleDisplayName</key><string>RAM Watch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>AppGroupID</key><string>com.yourname.ramwatch.shared</string>
  <key>NSAppTransportSecurity</key>
  <dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP"
