#!/usr/bin/env bash
# Builds the example app for Maestro e2e flows. Native projects are generated, not committed.
# Usage: scripts/build-maestro-example-app.sh android <apk-out-dir>
#        scripts/build-maestro-example-app.sh ios <simulator-udid> <derived-data-dir>
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLATFORM="${1:?platform android or ios}"
cd "$ROOT"

bun run example:build

# `cap sync` rewrites the plugin's root Package.swift to point at the example app's node_modules.
# Restore it on exit so a local or CI run never leaves that edit in the working tree.
PACKAGE_BACKUP="$(mktemp)"
cp "$ROOT/Package.swift" "$PACKAGE_BACKUP"
trap 'cp "$PACKAGE_BACKUP" "$ROOT/Package.swift"; rm -f "$PACKAGE_BACKUP"' EXIT

cd example-app

case "$PLATFORM" in
  android)
    OUT_DIR="${2:?apk output dir}"
    [ -d android ] || bunx cap add android
    bunx cap sync android
    (cd android && ./gradlew assembleDebug)
    mkdir -p "$OUT_DIR"
    cp android/app/build/outputs/apk/debug/app-debug.apk "$OUT_DIR/example.apk"
    ;;
  ios)
    UDID="${2:?simulator udid or generic}"
    DERIVED="${3:?derived data dir}"
    [ -d ios ] || bunx cap add ios
    bunx cap sync ios
    if [ -d ios/App/App.xcworkspace ]; then
      TARGET=(-workspace ios/App/App.xcworkspace)
    else
      TARGET=(-project ios/App/App.xcodeproj)
    fi
    if [ "$UDID" = "generic" ]; then
      DESTINATION=(-destination "generic/platform=iOS Simulator")
    else
      DESTINATION=(-destination "id=$UDID")
    fi
    xcodebuild "${TARGET[@]}" -scheme App -configuration Debug "${DESTINATION[@]}" \
      -derivedDataPath "$DERIVED" build
    if [ "$UDID" != "generic" ]; then
      xcrun simctl install "$UDID" "$DERIVED/Build/Products/Debug-iphonesimulator/App.app"
    fi
    ;;
  *)
    echo "unknown platform: $PLATFORM" >&2
    exit 2
    ;;
esac
