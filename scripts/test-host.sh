#!/bin/zsh
# Builds and opens "OKLCH Test Host.app", a scratch app for trying the
# installed picker. Replaces a copy that's already running. Run scripts/build.sh --install first.
set -euo pipefail
ROOT="${0:A:h:h}"
APP="$ROOT/build/OKLCH Test Host.app"
pkill -f "^$APP/Contents/MacOS/TestHost" && sleep 0.5 || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/Resources/Icons/OKLCHSwatch.icns" "$APP/Contents/Resources/"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -o "$APP/Contents/MacOS/TestHost" "$ROOT/Tools/TestHost/main.swift"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TestHost</string>
<key>CFBundleIdentifier</key><string>org.slawson.OKLCHPicker.TestHost</string>
<key>CFBundleName</key><string>OKLCH Test Host</string>
<key>CFBundleIconFile</key><string>OKLCHSwatch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1
# Tell macOS the app changed; otherwise the Dock can keep showing an old icon.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
open "$APP"
