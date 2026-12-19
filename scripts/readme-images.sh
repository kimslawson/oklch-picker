#!/bin/zsh
# Regenerates the README's pictures in docs/images, light and dark:
# - colors-window-*: the installed picker in the real Colors window, at its
#   smallest size (needs Screen Recording permission for the terminal)
# - shades-1-percent-*, advanced-*: rendered by scripts/snapshot.sh
# Run scripts/build.sh --install first.
set -euo pipefail
ROOT="${0:A:h:h}"
OUT="$ROOT/docs/images"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT" "$ROOT/build/obj"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  -o "$ROOT/build/obj/panel-host" "$ROOT/Tools/PanelHost/main.swift"
for MODE in light dark; do
  "$ROOT/build/obj/panel-host" "$TMP" "--$MODE" --width 225 --height 333 --hold 2.5 --capture "$OUT/colors-window-$MODE.png"
done
"$ROOT/scripts/snapshot.sh" "$TMP" > /dev/null
for MODE in light dark; do
  cp "$TMP/picker-fine-$MODE.png" "$OUT/shades-1-percent-$MODE.png"
  cp "$TMP/advanced-$MODE.png" "$OUT/advanced-$MODE.png"
done
ls -la "$OUT"
