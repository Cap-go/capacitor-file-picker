#!/usr/bin/env bash
# Pick an available iPhone simulator UDID for Maestro CI (lighter devices boot faster).
set -euo pipefail

python3 - <<'PY'
import json
import subprocess
import sys

prefs = (
    "iPhone 16e",
    "iPhone 16",
    "iPhone 15",
    "iPhone SE (3rd generation)",
)

data = json.loads(
    subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "-j"],
        text=True,
    )
)

def iphone_devices():
    for runtime, devices in data.get("devices", {}).items():
        if "iOS" not in runtime and "iphone" not in runtime.lower():
            continue
        for device in devices:
            if not device.get("isAvailable", True):
                continue
            name = device.get("name", "")
            if name.startswith("iPhone"):
                yield name, device["udid"]

by_name = {name: udid for name, udid in iphone_devices()}

for model in prefs:
    udid = by_name.get(model)
    if udid:
        sys.stdout.write(udid)
        sys.exit(0)

for name, udid in iphone_devices():
    sys.stdout.write(udid)
    sys.exit(0)

sys.stderr.write("no available iPhone simulator\n")
sys.exit(1)
PY