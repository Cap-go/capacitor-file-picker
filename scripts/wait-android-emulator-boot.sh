#!/usr/bin/env bash
# Wait until the Android emulator reports boot completed and package manager is up.
set -euo pipefail

ADB=(adb)
if [ -n "${ANDROID_SERIAL:-}" ]; then
  ADB=(adb -s "$ANDROID_SERIAL")
elif [ -n "${ANDROID_DEVICE:-}" ]; then
  ADB=(adb -s "$ANDROID_DEVICE")
fi

BOOT_DEADLINE=$((SECONDS + 180))
while true; do
  state="$("${ADB[@]}" get-state 2>/dev/null | tr -d '\r' || true)"
  if [ "$state" = "device" ]; then
    break
  fi
  if [ "$SECONDS" -ge "$BOOT_DEADLINE" ]; then
    echo "android emulator adb device not ready within 180s (last state: ${state:-unknown})" >&2
    exit 1
  fi
  sleep 1
done
while true; do
  boot="$("${ADB[@]}" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
  if [ "$boot" = "1" ]; then
    break
  fi
  if [ "$SECONDS" -ge "$BOOT_DEADLINE" ]; then
    echo "android emulator sys.boot_completed not set within 180s" >&2
    exit 1
  fi
  sleep 1
done

while ! "${ADB[@]}" shell pm path android >/dev/null 2>&1; do
  if [ "$SECONDS" -ge "$BOOT_DEADLINE" ]; then
    echo "android package manager not ready within 180s" >&2
    exit 1
  fi
  sleep 1
done