#!/bin/zsh
# Makes the README's demo GIFs from sample data. Needs ffmpeg.
# Usage: scripts/clips.sh [output-folder]
set -euo pipefail

ROOT="${0:A:h:h}"
OUT="${1:-$ROOT/docs/images}"
BUILD="${MRIGORA_BUILD_DIR:-$HOME/Library/Caches/Mrigora/build}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

command -v ffmpeg >/dev/null || { echo "clips.sh needs ffmpeg (brew install ffmpeg)" >&2; exit 1; }
xcrun swiftc -O "$ROOT/scripts/clips.swift" -o "$WORK/compose" &
compiler=$!
"$ROOT/scripts/build-app.sh" >/dev/null
wait $compiler
"$BUILD/Mrigora.app/Contents/MacOS/Mrigora" --clips "$WORK/clips"

mkdir -p "$OUT"
jobs=()
for clip in "$WORK"/clips/*(/); do
    "$WORK/compose" "$clip" | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgba -s 1200x840 -r 15 -i - \
        -vf "split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
        "$OUT/${clip:t}.gif" &
    jobs+=($!)
done
for job in $jobs; do wait $job; done
