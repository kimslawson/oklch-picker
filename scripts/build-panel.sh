#!/bin/zsh
# Builds "OKLCH Panel.app": the OKLCH picker in a floating window that drives
# Affinity through the OKLCH Live helper script.
#   scripts/build-panel.sh          build into build/
#   scripts/build-panel.sh --open   build and launch it
set -euo pipefail
ROOT="${0:A:h:h}"
APP="$ROOT/build/OKLCH Panel.app"

"$ROOT/scripts/build-affinity.sh" > /dev/null
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ROOT/build/obj"

for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -module-name OKLCHPanel -target "$ARCH-apple-macos14.0" \
    -o "$ROOT/build/obj/OKLCHPanel-$ARCH" \
    "$ROOT"/Sources/OKLCHCore/*.swift "$ROOT"/Sources/OKLCHPicker/*.swift "$ROOT"/Sources/OKLCHPanel/*.swift
done
lipo -create "$ROOT/build/obj/OKLCHPanel-arm64" "$ROOT/build/obj/OKLCHPanel-x86_64" -output "$APP/Contents/MacOS/OKLCHPanel"

cp "$ROOT/affinity/dist/OKLCHLive.js" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>OKLCHPanel</string>
  <key>CFBundleIdentifier</key><string>org.slawson.OKLCHPanel</string>
  <key>CFBundleName</key><string>OKLCH Panel</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
codesign --force --sign - "$APP" > /dev/null 2>&1
echo "Built $APP"
[[ "${1:-}" == "--open" ]] && open "$APP"
true
