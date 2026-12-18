#!/bin/zsh
# Drives the picker's controls offscreen and checks that sliders, fields and
# shades stay in step. See Tools/InteractionTest/main.swift.
set -euo pipefail
ROOT="${0:A:h:h}"
mkdir -p "$ROOT/build/obj"
swiftc -swift-version 5 -module-name OKLCHPicker -target "$(uname -m)-apple-macos14.0" \
  -o "$ROOT/build/obj/interaction-test" \
  "$ROOT"/Sources/OKLCHCore/*.swift "$ROOT"/Sources/OKLCHPicker/*.swift "$ROOT"/Tools/InteractionTest/main.swift
"$ROOT/build/obj/interaction-test"
