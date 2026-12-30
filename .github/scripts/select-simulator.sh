#!/bin/bash
# Picks one available iPhone simulator on the newest installed iOS runtime for the
# SiddurTests run and writes its UDID and name to GITHUB_OUTPUT (and stdout).
set -euo pipefail

SIMCTL_JSON="$(xcrun simctl list devices available -j)" python3 - <<'PY' | tee -a "${GITHUB_OUTPUT:-/dev/null}"
import json
import os
import sys

catalog = json.loads(os.environ["SIMCTL_JSON"])["devices"]
best = None
for runtime, devices in catalog.items():
    # Runtime ids look like com.apple.CoreSimulator.SimRuntime.iOS-27-2
    if ".iOS-" not in runtime:
        continue
    version = tuple(int(part) for part in runtime.rsplit(".iOS-", 1)[1].split("-"))
    for device in devices:
        if device.get("isAvailable") and device["name"].startswith("iPhone"):
            candidate = (version, device["name"], device["udid"])
            if best is None or candidate > best:
                best = candidate
if best is None:
    print("::error title=No iPhone simulator::No available iPhone simulator runtime on this runner.", file=sys.stderr)
    sys.exit(1)
version, name, udid = best
print(f"Using simulator {name} ({udid}) on iOS {'.'.join(map(str, version))}", file=sys.stderr)
print(f"simulator_udid={udid}")
print(f"simulator_name={name}")
PY
