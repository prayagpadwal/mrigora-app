#!/bin/zsh
# Builds Mrigora and installs it in /Applications, so it shows up in
# Launchpad, Spotlight and the Applications folder. Usage: scripts/install.sh
set -euo pipefail

ROOT="${0:A:h:h}"
BUILD="${MRIGORA_BUILD_DIR:-$HOME/Library/Caches/Mrigora/build}"

"$ROOT/scripts/build-app.sh" >/dev/null
pkill -f 'MacOS/Mrigora' || true
ditto "$BUILD/Mrigora.app" /Applications/Mrigora.app
echo "Installed /Applications/Mrigora.app"
