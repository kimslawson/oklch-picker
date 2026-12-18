#!/bin/zsh
# Builds OKLCHPicker.colorPicker (universal: Apple silicon + Intel).
#   scripts/build.sh            build into build/
#   scripts/build.sh --install  build, then copy into ~/Library/ColorPickers
set -euo pipefail

ROOT="${0:A:h:h}"
BUILD="$ROOT/build"
BUNDLE="$BUILD/OKLCHPicker.colorPicker"
SOURCES=("$ROOT"/Sources/OKLCHCore/*.swift "$ROOT"/Sources/OKLCHPicker/*.swift)

rm -rf "$BUNDLE" "$BUILD"/obj/OKLCHPicker-*(N)  # (N): fine if there are none yet
mkdir -p "$BUNDLE/Contents/MacOS" "$BUILD/obj"

for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -module-name OKLCHPicker \
    -target "$ARCH-apple-macos14.0" \
    -emit-library -Xlinker -bundle \
    -o "$BUILD/obj/OKLCHPicker-$ARCH" \
    "${SOURCES[@]}"
done

lipo -create "$BUILD/obj/OKLCHPicker-arm64" "$BUILD/obj/OKLCHPicker-x86_64" \
  -output "$BUNDLE/Contents/MacOS/OKLCHPicker"
cp "$ROOT/Resources/Info.plist" "$BUNDLE/Contents/Info.plist"

# Ad-hoc signature: enough to run on this Mac. Distributing to other Macs
# needs a Developer ID signature and notarization.
codesign --force --sign - "$BUNDLE"
echo "Built $BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Library/ColorPickers"
  mkdir -p "$DEST"
  rm -rf "$DEST/OKLCHPicker.colorPicker"
  cp -R "$BUNDLE" "$DEST/"
  echo "Installed to $DEST/OKLCHPicker.colorPicker"
  echo "Quit and reopen any app that already had its Colors window open."
fi
