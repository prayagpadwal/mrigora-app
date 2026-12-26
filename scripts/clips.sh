#!/bin/zsh
# Makes the README's demo clips from sample data. Needs ffmpeg with SVT-AV1.
# Each clip comes twice: a 60 fps AVIF in full color, and a 50 fps GIF (the
# fastest a GIF can go) for Safari, which plays large AVIF clips too slowly.
# Usage: scripts/clips.sh [output-folder]
set -euo pipefail

ROOT="${0:A:h:h}"
OUT="${1:-$ROOT/docs/images}"
BUILD="${MRIGORA_BUILD_DIR:-$HOME/Library/Caches/Mrigora/build}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export SVT_LOG=1  # errors only
command -v ffmpeg >/dev/null || { echo "clips.sh needs ffmpeg (brew install ffmpeg)" >&2; exit 1; }
xcrun swiftc -O "$ROOT"/scripts/demo/{Shared,clips/main}.swift -o "$WORK/compose" &
compiler=$!
"$ROOT/scripts/build-app.sh" >/dev/null
wait $compiler
"$BUILD/Mrigora.app/Contents/MacOS/Mrigora" --clips "$WORK/clips"

mkdir -p "$OUT"
jobs=()
for clip in "$WORK"/clips/*(/); do
    "$WORK/compose" "$clip" 60 | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgba -s 1920x1344 -r 60 -i - \
        -vf "scale=out_color_matrix=bt709:out_range=full,format=yuv420p" \
        -color_primaries bt709 -color_trc iec61966-2-1 -colorspace bt709 -color_range pc \
        -c:v libsvtav1 -preset 6 -crf 20 -g 120 -svtav1-params tune=0 -loop 0 "$OUT/${clip:t}.avif" &
    jobs+=($!)
    "$WORK/compose" "$clip" 50 | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgba -s 1920x1344 -r 50 -i - \
        -vf "scale=1440:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
        "$OUT/${clip:t}.gif" &
    jobs+=($!)
done
for job in $jobs; do wait $job; done
