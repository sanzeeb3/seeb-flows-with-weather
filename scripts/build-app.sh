#!/usr/bin/env bash
# Builds "Seeb Flows With Weather.app" into ./build (ad-hoc signed).
# Usage: scripts/build-app.sh [version]   e.g. scripts/build-app.sh 0.2.0
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Seeb Flows With Weather"
EXECUTABLE="SeebFlowsWithWeather"
VERSION="${1:-${VERSION:-0.1.0}}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/${APP_NAME}.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"
sed -e "s/__VERSION__/${VERSION}/" -e "s/__BUILD__/${BUILD_NUMBER}/" \
    Support/Info.plist > "$APP/Contents/Info.plist"

codesign --force --sign - "$APP"

echo "Built: $APP (v${VERSION}, build ${BUILD_NUMBER})"
