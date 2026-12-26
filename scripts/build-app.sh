#!/bin/zsh
# Builds Mrigora.app with SwiftPM and signs it to run locally (ad hoc, free).
#
# Build products go to ~/Library/Caches/Mrigora/build, outside the
# project: cloud drives tag synced files with metadata that codesign rejects.
set -euo pipefail

ROOT="${0:A:h:h}"
BUILD="${MRIGORA_BUILD_DIR:-$HOME/Library/Caches/Mrigora/build}"
APP="$BUILD/Mrigora.app"

swift build --package-path "$ROOT" --scratch-path "$BUILD" -c release --product Mrigora

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$BUILD/release/Mrigora" "$APP/Contents/MacOS/Mrigora"
# Keep debug symbols beside the app (for reading crash reports), then strip
# them from the shipped binary: less than half the size, same speed.
dsymutil "$APP/Contents/MacOS/Mrigora" -o "$BUILD/Mrigora.dSYM" 2>/dev/null || true
strip -x -S "$APP/Contents/MacOS/Mrigora"

# Shortcuts and Siri find Mrigora's actions through this file.
if ! "$ROOT/scripts/appintents.sh" "$BUILD" "$APP/Contents/Resources" >"$BUILD/appintents.log" 2>&1; then
  echo "warning: Shortcuts actions left out; see $BUILD/appintents.log" >&2
fi

# Every build says which commit it is, so bug reports can name the build.
BUILD_NUMBER=$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)
COMMIT=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Mrigora</string>
  <key>CFBundleIdentifier</key><string>app.mrigora.mac</string>
  <key>CFBundleExecutable</key><string>Mrigora</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>MrigoraCommit</key><string>$COMMIT</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>Mrigora shows and searches the files on your Desktop.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Mrigora shows and searches the files in your Documents folder.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Mrigora shows and searches the files in your Downloads folder.</string>
  <key>NSAppleEventsUsageDescription</key><string>Mrigora asks Finder to move apps that need your password to the Trash.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>Mrigora shows files on external drives.</string>
</dict></plist>
EOF

# macOS remembers Desktop/Documents/Downloads access per signature. An
# ad-hoc signature changes every build, so it asks again each time; a fixed
# certificate named "Mrigora Dev" (see README) makes it remember.
IDENTITY="${MRIGORA_SIGN_IDENTITY:-Mrigora Dev}"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$IDENTITY\""; then
  codesign --force --sign "$IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP"
