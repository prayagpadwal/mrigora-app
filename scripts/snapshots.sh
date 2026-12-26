#!/bin/zsh
# Renders every screen with sample data, light and dark, to PNG files.
# Needs no Screen Recording permission. Usage: scripts/snapshots.sh [output-folder]
set -euo pipefail

ROOT="${0:A:h:h}"
OUT="${1:-$HOME/Library/Caches/Mrigora/snapshots}"
BUILD="${MRIGORA_BUILD_DIR:-$HOME/Library/Caches/Mrigora/build}"
TIMEOUT_SECONDS=120

"$ROOT/scripts/build-app.sh" >/dev/null
"$BUILD/Mrigora.app/Contents/MacOS/Mrigora" --snapshots "$OUT" &
pid=$!
( sleep $TIMEOUT_SECONDS; kill $pid 2>/dev/null && echo "Snapshot run timed out" >&2 ) &
watchdog=$!
wait $pid
kill $watchdog 2>/dev/null || true
