#!/bin/zsh
# Opens the real Colors window with the installed picker and saves a PNG of it.
# Run scripts/build.sh --install first.
#   scripts/panel-test.sh [output-dir] [--min] [--noalpha] [--dump]   (default dir: build/snapshots)
#     --min      shrink the Colors window to its minimum and report the picker's height
#     --noalpha  hide the Opacity slider
#     --dump     print the Colors window's view hierarchy
set -euo pipefail
ROOT="${0:A:h:h}"
OUT="${1:-$ROOT/build/snapshots}"
mkdir -p "$OUT" "$ROOT/build/obj"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  -o "$ROOT/build/obj/panel-host" "$ROOT/Tools/PanelHost/main.swift"
"$ROOT/build/obj/panel-host" "$OUT" "${@:2}"
