#!/usr/bin/env python3
"""Prints the UDID of the best available iPhone simulator (newest iOS; prefers a Plus model)."""
import json, re, subprocess, sys

data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"]))
best = None
for runtime, devices in data.get("devices", {}).items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not m:
        continue
    version = (int(m.group(1)), int(m.group(2)))
    for d in devices:
        name = d.get("name", "")
        if not name.startswith("iPhone"):
            continue
        score = (version, 2 if "16 Plus" in name else 1 if "Plus" in name else 0, name)
        if best is None or score > best[0]:
            best = (score, d["udid"], name, runtime)
if best is None:
    sys.exit("No iPhone simulator available")
print(best[1])
print(f"Selected {best[2]} ({best[3]})", file=sys.stderr)
