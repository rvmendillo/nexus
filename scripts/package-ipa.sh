#!/usr/bin/env bash
# Packages a built NEXUS.app into two IPAs:
#   NEXUS-unsigned.ipa              - no signature; Sideloadly / AltStore / SideStore re-sign it.
#   NEXUS-adhoc-entitlements.ipa    - ad-hoc signed with App/NEXUS.entitlements embedded
#                                     (increased memory limit for big local models; TrollStore-ready).
# usage: scripts/package-ipa.sh <path/to/NEXUS.app> [out-dir]
set -euo pipefail
APP="$1"
OUT="${2:-dist}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$OUT"
OUT_ABS="$(cd "$OUT" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

test -d "$APP" || { echo "App bundle not found: $APP" >&2; exit 1; }

# 1) Unsigned
mkdir -p "$WORK/unsigned/Payload"
cp -R "$APP" "$WORK/unsigned/Payload/NEXUS.app"
find "$WORK/unsigned/Payload" -name "_CodeSignature" -type d -prune -exec rm -rf {} +
rm -f "$WORK/unsigned/Payload/NEXUS.app/embedded.mobileprovision"
(cd "$WORK/unsigned" && zip -qry "$OUT_ABS/NEXUS-unsigned.ipa" Payload)

# 2) Ad-hoc signed with entitlements
mkdir -p "$WORK/adhoc/Payload"
cp -R "$APP" "$WORK/adhoc/Payload/NEXUS.app"
APPDIR="$WORK/adhoc/Payload/NEXUS.app"
if [ -d "$APPDIR/Frameworks" ]; then
  for fw in "$APPDIR/Frameworks/"*; do
    codesign --force --sign - --timestamp=none "$fw"
  done
fi
codesign --force --sign - --timestamp=none --entitlements "$ROOT/App/NEXUS.entitlements" "$APPDIR"
codesign -d --entitlements :- "$APPDIR" | head -30 || true
(cd "$WORK/adhoc" && zip -qry "$OUT_ABS/NEXUS-adhoc-entitlements.ipa" Payload)

ls -lh "$OUT_ABS"
