#!/usr/bin/env bash
# Builds llama.xcframework (llama.cpp + ggml Metal + mtmd multimodal) for iOS.
#
# The llama.cpp source is pinned through the llama-cpp-python sdist on PyPI, which vendors
# an exact llama.cpp commit (0.3.38 -> ggml-org/llama.cpp@f5e6915c2). The sdist is verified by
# SHA-256 so every CI build compiles the same, reviewed C API that App/Sources/AI is written against.
#
# usage: scripts/build-llama.sh [output-dir]        (default: Vendor)
#        BUILDS="ios-device ios-sim" scripts/build-llama.sh
set -euo pipefail

LLAMA_PY_VERSION="${LLAMA_PY_VERSION:-0.3.38}"
LLAMA_PY_SHA256="${LLAMA_PY_SHA256:-0570c9736b5e2a239b651da18687238eeba7fc2369dcdfd8cbb009dc1321e23f}"
LLAMA_PY_URL="${LLAMA_PY_URL:-https://files.pythonhosted.org/packages/6c/50/e3eba8a25c3927659da15d80bdc3f5ce8692f4f7cda16eeabde5185e1164/llama_cpp_python-0.3.38.tar.gz}"
BUILDS="${BUILDS:-ios-device ios-sim}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$ROOT/Vendor}"
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> Downloading llama-cpp-python ${LLAMA_PY_VERSION} sdist"
curl -fsSL --retry 4 --retry-delay 3 -o "$WORK/src.tar.gz" "$LLAMA_PY_URL"
echo "${LLAMA_PY_SHA256}  $WORK/src.tar.gz" | shasum -a 256 -c -

tar xzf "$WORK/src.tar.gz" -C "$WORK"
SRC="$(ls -d "$WORK"/llama_cpp_python-*/vendor/llama.cpp)"
cd "$SRC"

# iOS 18 is the app minimum; raising the framework minimum lets clang use newer Metal/SDK paths.
sed -i '' 's/^IOS_MIN_OS_VERSION=.*/IOS_MIN_OS_VERSION=18.0/' build-xcframework.sh
chmod +x build-xcframework.sh

echo "==> Building llama.xcframework for: ${BUILDS}"
# shellcheck disable=SC2086
./build-xcframework.sh ${BUILDS}

mkdir -p "$OUT_DIR"
rm -rf "$OUT_DIR/llama.xcframework"
cp -R build-apple/llama.xcframework "$OUT_DIR/"
echo "==> Done: $OUT_DIR/llama.xcframework"
ls "$OUT_DIR/llama.xcframework"
