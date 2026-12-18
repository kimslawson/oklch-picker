#!/bin/zsh
# Renders the extra (unused) icon artwork into Resources/Icons:
# the OKLCH swatch icon (PNGs, .iconset, .icns) and the hue ring with and
# without a checkmark. See Tools/Icons/main.swift.
set -euo pipefail
ROOT="${0:A:h:h}"
OUT="$ROOT/Resources/Icons"
mkdir -p "$ROOT/build/obj" "$OUT"
swiftc -swift-version 5 -module-name OKLCHPicker -target "$(uname -m)-apple-macos14.0" \
  -o "$ROOT/build/obj/icons" \
  "$ROOT"/Sources/OKLCHCore/*.swift "$ROOT"/Sources/OKLCHPicker/*.swift "$ROOT"/Tools/Icons/main.swift
"$ROOT/build/obj/icons" "$OUT"
iconutil --convert icns "$OUT/OKLCHSwatch.iconset" --output "$OUT/OKLCHSwatch.icns"
echo "Wrote $OUT/OKLCHSwatch.icns"
