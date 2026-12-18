#!/bin/zsh
# Renders the picker views to PNGs (light and dark) for a quick visual check.
#   scripts/snapshot.sh [output-dir]   (default: build/snapshots)
set -euo pipefail
ROOT="${0:A:h:h}"
OUT="${1:-$ROOT/build/snapshots}"
mkdir -p "$OUT" "$ROOT/build/obj"
swiftc -swift-version 5 -module-name OKLCHPicker -target "$(uname -m)-apple-macos14.0" \
  -o "$ROOT/build/obj/snapshot" \
  "$ROOT"/Sources/OKLCHCore/*.swift "$ROOT"/Sources/OKLCHPicker/*.swift "$ROOT"/Tools/Snapshot/main.swift
"$ROOT/build/obj/snapshot" "$OUT"
