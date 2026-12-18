#!/bin/zsh
# Builds the Affinity scripts (each one self-contained, as Affinity runs them):
#   affinity/dist/OKLCH.js        = core.js + affinity.js + main.js + main()       (the dialog)
#   affinity/dist/OKLCHLive.js    = core.js + affinity.js + live.js + startLive()  (OKLCH Panel's helper)
# and, with --test FILE, a test script = core.js + affinity.js + FILE, for
# running headlessly through scripts/affinity-mcp.py.
#   scripts/build-affinity.sh
#   scripts/build-affinity.sh --test affinity/test/apply.affinity.js   (prints the path)
set -euo pipefail
ROOT="${0:A:h:h}"
SRC="$ROOT/affinity/src"
OUT="$ROOT/affinity/dist"
mkdir -p "$OUT"

# core.js ends with a Node-only module.exports line; drop it for Affinity.
core() { grep -v '^if (typeof module' "$SRC/core.js"; }

if [[ "${1:-}" == "--test" ]]; then
  TEST="$OUT/test-$(basename "$2")"
  { core; echo; cat "$SRC/affinity.js"; echo; cat "$2"; } > "$TEST"
  echo "$TEST"
  exit 0
fi

HEADER="// Built from affinity/src by scripts/build-affinity.sh. Edit the sources, not this file."
{
  echo "// OKLCH for Affinity: the dialog."; echo "$HEADER"; echo
  core; echo
  cat "$SRC/affinity.js"; echo
  cat "$SRC/main.js"; echo
  echo "main();"
} > "$OUT/OKLCH.js"
{
  echo "// OKLCH Live for Affinity: the helper script for the OKLCH Panel app."; echo "$HEADER"; echo
  core; echo
  cat "$SRC/affinity.js"; echo
  cat "$SRC/live.js"; echo
  echo "startLive();"
} > "$OUT/OKLCHLive.js"
for f in OKLCH.js OKLCHLive.js; do
  node --check "$OUT/$f"
  echo "Built $OUT/$f ($(wc -l < "$OUT/$f" | tr -d ' ') lines)"
done
