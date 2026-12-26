#!/bin/zsh
# Makes the demo video, with music and click sounds, from sample data.
# Needs ffmpeg. Usage: scripts/video.sh [output.mp4]
set -euo pipefail

ROOT="${0:A:h:h}"
BUILD="${MRIGORA_BUILD_DIR:-$HOME/Library/Caches/Mrigora/build}"
OUT="${1:-$BUILD/mrigora-demo.mp4}"
PARTS=6
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

command -v ffmpeg >/dev/null || { echo "video.sh needs ffmpeg (brew install ffmpeg)" >&2; exit 1; }
jobs=()
xcrun swiftc -O "$ROOT"/scripts/demo/{Shared,video/main}.swift -o "$WORK/video" & jobs+=($!)
xcrun swiftc -O "$ROOT/scripts/demo/sound/main.swift" -o "$WORK/sound" & jobs+=($!)
"$ROOT/scripts/build-app.sh" >/dev/null
for job in $jobs; do wait $job; done

TOUR="${MRIGORA_TOUR_DIR:-$WORK/tour}"   # reuse scenes already filmed, if given
[[ -d "$TOUR" ]] || "$BUILD/Mrigora.app/Contents/MacOS/Mrigora" --tour "$TOUR"
ICON="$ROOT/Resources/AppIcon.png"

# Draw the parts side by side, then join them.
jobs=()
"$WORK/video" "$TOUR" "$ICON" events > "$WORK/events.json"
"$WORK/sound" "$WORK/events.json" "$WORK/music.wav" "$WORK/effects.wav" & jobs+=($!)
for part in {0..$((PARTS - 1))}; do
    "$WORK/video" "$TOUR" "$ICON" $part $PARTS | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgba -s 2560x1440 -r 60 -i - \
        -vf "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p" \
        -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
        -c:v libx264 -preset medium -tune animation -crf 19 -threads 3 "$WORK/part$part.mp4" & jobs+=($!)
    echo "file 'part$part.mp4'" >> "$WORK/parts.txt"
done
for job in $jobs; do wait $job; done

mkdir -p "${OUT:h}"
ffmpeg -loglevel error -y -f concat -i "$WORK/parts.txt" -i "$WORK/music.wav" -i "$WORK/effects.wav" \
    -filter_complex "[1]loudnorm=I=-19:TP=-2:LRA=9,aresample=48000[m];[2]volume=0.8[e];[m][e]amix=inputs=2:normalize=0,alimiter=limit=0.89[a]" \
    -map 0:v -map "[a]" -c:v copy -c:a aac -b:a 192k -movflags +faststart -map_metadata -1 "$OUT"
echo "$OUT"
