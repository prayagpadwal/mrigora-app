#!/bin/zsh
# Makes Metadata.appintents, which Shortcuts and Siri read to find
# Mrigora's actions. Xcode does this in its build; SwiftPM doesn't, so this
# compiles the app module once more to record the actions' constant values,
# then runs Apple's metadata tool on them.
#
# Usage: appintents.sh <build dir> <output dir>
set -euo pipefail

ROOT="${0:A:h:h}"
BUILD="$1"
OUT="$2"
WORK="$BUILD/appintents"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SDK=$(xcrun --sdk macosx --show-sdk-path)
TARGET=arm64-apple-macos14.0

rm -rf "$WORK"
mkdir -p "$WORK"
ls "$ROOT"/Sources/MrigoraApp/*.swift > "$WORK/sources.txt"
# The protocols whose conformances carry App Intents metadata.
echo '["AppIntent","AppEntity","TransientEntity","AppEnum","EntityQuery","AppShortcutsProvider","DynamicOptionsProvider","_IntentValueRepresentable"]' \
    > "$WORK/protocols.json"

xcrun swiftc -wmo -module-name Mrigora -parse-as-library -sdk "$SDK" -target "$TARGET" -swift-version 6 \
    -I "$BUILD/release" -c -o "$WORK/app.o" $(cat "$WORK/sources.txt") \
    -emit-const-values-path "$WORK/app.swiftconstvalues" \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$WORK/protocols.json"
echo "$WORK/app.swiftconstvalues" > "$WORK/consts.txt"

xcrun appintentsmetadataprocessor --output "$OUT" \
    --toolchain-dir "$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain" --module-name Mrigora \
    --sdk-root "$SDK" --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
    --platform-family macOS --deployment-target 14.0 --target-triple "$TARGET" \
    --source-file-list "$WORK/sources.txt" --swift-const-vals-list "$WORK/consts.txt" \
    --binary-file "$WORK/app.o" --quiet-warnings
