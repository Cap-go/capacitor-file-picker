#!/usr/bin/env bash
# Seeds fixtures and runs the Maestro flows in example-app/.maestro against a booted device.
# Usage: scripts/run-file-picker-maestro.sh android
#        scripts/run-file-picker-maestro.sh ios [simulator-udid]
# Env: MAESTRO_OUT (default maestro-artifacts) for logs, JUnit XML and debug output.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLATFORM="${1:?platform android or ios}"
OUT="${MAESTRO_OUT:-$ROOT/maestro-artifacts}"
mkdir -p "$OUT"
FIXTURES="$(mktemp -d)"
trap 'rm -rf "$FIXTURES"' EXIT

case "$PLATFORM" in
  android)
    # Use ANDROID_SERIAL (or MAESTRO_DEVICE) to target one emulator when several are attached.
    SERIAL="${ANDROID_SERIAL:-${MAESTRO_DEVICE:-}}"
    ADB=(adb)
    [ -n "$SERIAL" ] && ADB=(adb -s "$SERIAL")
    if [ "${MAESTRO_SKIP_ANDROID_BOOT_WAIT:-0}" != "1" ]; then
      ANDROID_SERIAL="$SERIAL" bash "$ROOT/scripts/wait-android-emulator-boot.sh"
    fi
    printf 'alpha-bytes' > "$FIXTURES/fp19-alpha.txt"      # 11 bytes
    printf 'bravo-bytes!' > "$FIXTURES/fp19-bravo.txt"     # 12 bytes
    printf 'charlie-bytes' > "$FIXTURES/fp19-charlie.txt"  # 13 bytes
    # 32 MB so a 1 ms copy budget cannot be met, which makes the timeout flow deterministic.
    dd if=/dev/zero of="$FIXTURES/fp19-large.bin" bs=1048576 count=32 2>/dev/null
    for f in fp19-alpha.txt fp19-bravo.txt fp19-charlie.txt fp19-large.bin; do
      "${ADB[@]}" push "$FIXTURES/$f" "/sdcard/Download/$f" >/dev/null
      "${ADB[@]}" shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Download/$f" >/dev/null
    done
  "${ADB[@]}" shell am broadcast -a android.intent.action.MEDIA_MOUNTED -d "file:///sdcard/Download" >/dev/null || true
    DEVICE_ARGS=()
    [ -n "$SERIAL" ] && DEVICE_ARGS=(--device "$SERIAL")
    ANDROID_MAESTRO_ARGS=(--format junit --output "$OUT/android-junit.xml")
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
      ANDROID_MAESTRO_ARGS+=(--test-output-dir "$OUT/android-test-output")
    else
      ANDROID_MAESTRO_ARGS+=(--debug-output "$OUT/android-debug")
    fi
    maestro ${DEVICE_ARGS[@]+"${DEVICE_ARGS[@]}"} test "${ANDROID_MAESTRO_ARGS[@]}" \
      "$ROOT/example-app/.maestro/android/99-ci-suite.yaml"
    ;;
  ios)
    UDID="${2:-${IOS_SIMULATOR_UDID:-booted}}"
    if [ "$UDID" != "booted" ] && [ "${MAESTRO_SKIP_IOS_BOOT_WAIT:-0}" != "1" ]; then
      bash "$ROOT/scripts/wait-ios-simulator-boot.sh" "$UDID"
    fi
    python3 - "$FIXTURES" <<'PY'
import struct, sys, zlib
def png(path, rgb):
    w = h = 64
    raw = b"".join(b"\x00" + bytes(rgb) * w for _ in range(h))
    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
    open(path, "wb").write(data)
png(sys.argv[1] + "/fp19-red.png", (220, 40, 40))
png(sys.argv[1] + "/fp19-green.png", (40, 180, 70))
png(sys.argv[1] + "/fp19-blue.png", (40, 80, 220))
PY
    xcrun simctl addmedia "$UDID" "$FIXTURES/fp19-red.png" "$FIXTURES/fp19-green.png" "$FIXTURES/fp19-blue.png"
    DEVICE_ARGS=()
    [ "$UDID" != "booted" ] && DEVICE_ARGS=(--device "$UDID")
    IOS_MAESTRO_ARGS=(--format junit --output "$OUT/ios-junit.xml")
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
      IOS_MAESTRO_ARGS+=(--test-output-dir "$OUT/ios-test-output")
    else
      IOS_MAESTRO_ARGS+=(--debug-output "$OUT/ios-debug")
    fi
    maestro ${DEVICE_ARGS[@]+"${DEVICE_ARGS[@]}"} test "${IOS_MAESTRO_ARGS[@]}" \
      "$ROOT/example-app/.maestro/ios/99-ci-suite.yaml"
    ;;
  *)
    echo "unknown platform: $PLATFORM" >&2
    exit 2
    ;;
esac
