#!/usr/bin/env bash
# CI wrapper: boot + install is done by the workflow; this runs Maestro once with one retry.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! bash "$ROOT/scripts/run-file-picker-maestro.sh" android; then
  adb shell am force-stop app.capgo.file.picker || true
  sleep 5
  bash "$ROOT/scripts/run-file-picker-maestro.sh" android
fi