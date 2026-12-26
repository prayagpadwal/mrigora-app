#!/bin/zsh
# Runs the test suite with build products outside the project
# (see scripts/build-app.sh for why).
set -euo pipefail

ROOT="${0:A:h:h}"
swift test --package-path "$ROOT" \
  --scratch-path "${MRIGORA_BUILD_DIR:-$HOME/Library/Caches/Mrigora/build}" "$@"
