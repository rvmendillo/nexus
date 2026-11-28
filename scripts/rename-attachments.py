#!/usr/bin/env python3
"""Rename files exported by `xcresulttool export attachments` to their human-readable names."""
import json, os, sys

out = sys.argv[1]
manifest = os.path.join(out, "manifest.json")
if not os.path.exists(manifest):
    sys.exit(0)

def walk(node):
    if isinstance(node, dict):
        if "exportedFileName" in node:
            yield node
        for v in node.values():
            yield from walk(v)
    elif isinstance(node, list):
        for v in node:
            yield from walk(v)

with open(manifest) as f:
    data = json.load(f)
for entry in walk(data):
    src = os.path.join(out, entry["exportedFileName"])
    name = entry.get("suggestedHumanReadableName") or entry["exportedFileName"]
    name = "".join(c if c.isalnum() or c in "-_." else "_" for c in name)
    if not os.path.splitext(name)[1]:
        name += os.path.splitext(src)[1]
    dst = os.path.join(out, name)
    if os.path.exists(src) and src != dst:
        os.replace(src, dst)
        print("exported", name)
