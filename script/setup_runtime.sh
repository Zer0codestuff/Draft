#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
BUILD_DIR="$ROOT_DIR/.runtime/build"
NATIVE="ON"
case "${1:-}" in
    "") ;;
    --portable) BUILD_DIR="$ROOT_DIR/.runtime/release-build"; NATIVE="OFF" ;;
    *) echo "Usage: $0 [--portable]" >&2; exit 2 ;;
esac
command -v cmake >/dev/null || { echo "Install CMake, then run this script again." >&2; exit 1; }
mkdir -p .runtime/source
if [[ ! -f .runtime/source/CMakeLists.txt ]]; then
    curl -fL --retry 2 https://github.com/ggml-org/llama.cpp/archive/refs/tags/v0.5.0.tar.gz -o .runtime/source.tar.gz
    tar -xzf .runtime/source.tar.gz -C .runtime/source --strip-components=1
fi
# Draft uses its native UI and starts the server with --no-webui. Avoid downloading
# or embedding an unrelated web frontend, including assets from a previous build.
if [[ -f .runtime/source/tools/ui/dist/index.html ]]; then
    echo "Remove custom tools/ui/dist assets from the runtime source before building Draft's runtime." >&2
    exit 1
fi
rm -rf "$BUILD_DIR/tools/ui/dist" "$BUILD_DIR/tools/ui/ui-gzip"
cmake -S .runtime/source -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
    -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE="$NATIVE" \
    -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_TOOLS=ON \
    -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF \
    -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON
cmake --build "$BUILD_DIR" --target llama-server -j 6
