#!/usr/bin/env bash
# Prints an xcodebuild -destination for the newest available iPhone simulator,
# so CI and agents don't hard-code a device name that a new Xcode may drop.
set -euo pipefail
id=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devs = json.load(sys.stdin)["devices"]
best = None
for runtime, items in devs.items():
    if "iOS" not in runtime:
        continue
    ver = tuple(int(x) for x in runtime.rsplit("iOS-", 1)[-1].split("-") if x.isdigit())
    for d in items:
        if d["name"].startswith("iPhone") and (best is None or ver > best[0]):
            best = (ver, d["udid"])
print(best[1] if best else "")
')
if [[ -z "$id" ]]; then
  echo "No iPhone simulator found. Install one in Xcode > Settings > Components." >&2
  exit 1
fi
echo "id=$id"
