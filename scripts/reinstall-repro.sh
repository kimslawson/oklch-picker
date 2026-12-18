#!/bin/zsh
# Reproduces the macOS bug where a third-party color picker vanishes from an
# open Colors window for good once its helper process exits (replacing the
# bundle on disk does not trigger it). Prints what the Colors window shows at
# each step and saves the helper's log alongside. See
# docs/feedback-color-picker-helper.md.
#   scripts/reinstall-repro.sh [replace|changed|kill]   (run scripts/build.sh --install first)
#     replace  swap in an identical copy of the bundle
#     changed  swap in a changed build (new version number and signature)
#     kill     leave the bundle alone, but make the picker helper die
set -euo pipefail
ROOT="${0:A:h:h}"
OUT="$ROOT/build/repro"
mkdir -p "$OUT" "$ROOT/build/obj"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  -o "$ROOT/build/obj/reinstall-repro" "$ROOT/Tools/ReinstallRepro/main.swift"
SCENARIO="${1:-replace}"
SOURCE="$ROOT/build/OKLCHPicker.colorPicker"
if [[ "$SCENARIO" == "changed" ]]; then
  # Same code, but a new build number and a fresh signature, like any rebuild.
  rm -rf "$OUT/changed" && mkdir -p "$OUT/changed" && cp -R "$SOURCE" "$OUT/changed/"
  SOURCE="$OUT/changed/OKLCHPicker.colorPicker"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%s)" "$SOURCE/Contents/Info.plist"
  codesign --force --sign - "$SOURCE" 2>/dev/null
fi
MODE="replace"; [[ "$SCENARIO" == "kill" ]] && MODE="kill"
START=$(date '+%Y-%m-%d %H:%M:%S')
"$ROOT/build/obj/reinstall-repro" "$SOURCE" "$MODE" | tee "$OUT/steps-$SCENARIO.txt"
sleep 1
/usr/bin/log show --start "$START" --style compact --info --debug \
  --predicate 'process BEGINSWITH "LegacyExternalColorPicker" OR subsystem == "org.slawson.OKLCHPicker" OR (process == "reinstall-repro" AND (eventMessage CONTAINS[c] "picker" OR eventMessage CONTAINS[c] "LegacyExternal"))' \
  > "$OUT/helper-$SCENARIO.log" 2>&1 || true
echo "Log: $OUT/helper-$SCENARIO.log ($(wc -l < "$OUT/helper-$SCENARIO.log" | tr -d ' ') lines)"
