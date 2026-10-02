#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
MODE="run"
CONFIGURATION="debug"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --build-only|--verify|--debug|--logs|--telemetry) MODE="$1"; shift ;;
        --configuration)
            [[ $# -ge 2 ]] || { echo "Missing build configuration." >&2; exit 2; }
            CONFIGURATION="$2"; shift 2 ;;
        *) echo "Usage: $0 [--build-only|--verify|--debug|--logs|--telemetry] [--configuration debug|release]" >&2; exit 2 ;;
    esac
done
[[ "$CONFIGURATION" == "debug" || "$CONFIGURATION" == "release" ]] || { echo "Use debug or release configuration." >&2; exit 2; }
APP_BUNDLE="$ROOT_DIR/dist/Draft.app"
RUNTIME_BUILD="${DRAFT_RUNTIME_BUILD:-$ROOT_DIR/.runtime/build}"
export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
if pgrep -x Draft >/dev/null 2>&1; then
    pkill -TERM -x Draft
    for ((attempt=0; attempt<50; attempt++)); do
        pgrep -x Draft >/dev/null 2>&1 || break
        sleep 0.1
    done
    if pgrep -x Draft >/dev/null 2>&1; then
        echo "Draft is still closing. Quit it before rebuilding." >&2
        exit 1
    fi
fi
swift build --disable-sandbox --configuration "$CONFIGURATION"
BUILD_BIN="$(swift build --disable-sandbox --configuration "$CONFIGURATION" --show-bin-path)/Draft"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BUILD_BIN" "$APP_BUNDLE/Contents/MacOS/Draft"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP_BUNDLE/Contents/Resources/"
if [[ -x "$RUNTIME_BUILD/bin/llama-server" ]]; then
    mkdir -p "$APP_BUNDLE/Contents/Resources/Runtime"
    cp "$RUNTIME_BUILD/bin/llama-server" "$APP_BUNDLE/Contents/Resources/Runtime/llama-server"
    cp .runtime/source/LICENSE "$APP_BUNDLE/Contents/Resources/Runtime/LICENSE-llama.cpp"
    cp .runtime/source/licenses/LICENSE-jsonhpp "$APP_BUNDLE/Contents/Resources/Runtime/"
    cp .runtime/source/vendor/cpp-httplib/LICENSE "$APP_BUNDLE/Contents/Resources/Runtime/LICENSE-cpp-httplib"
    cp .runtime/source/vendor/hash/xxhash/LICENSE "$APP_BUNDLE/Contents/Resources/Runtime/LICENSE-xxhash"
    cp .runtime/source/vendor/hash/rotate-bits/LICENSE.md "$APP_BUNDLE/Contents/Resources/Runtime/LICENSE-rotate-bits"
    cp .runtime/source/vendor/hash/sha256/LICENSE "$APP_BUNDLE/Contents/Resources/Runtime/LICENSE-sha256"
    codesign --force --sign - "$APP_BUNDLE/Contents/Resources/Runtime/llama-server"
fi
# Ad-hoc signatures default to a cdhash requirement, which changes on every build and makes macOS drop
# the Accessibility permission. An identifier requirement keeps the grant across local rebuilds.
codesign --force --sign - --identifier com.gabrielemonni.draft \
    --requirements '=designated => identifier "com.gabrielemonni.draft"' "$APP_BUNDLE"
case "$MODE" in
    --build-only) ;;
    run) open -n "$APP_BUNDLE" ;;
    --verify) open -n "$APP_BUNDLE"; sleep 1; pgrep -x Draft ;;
    --debug) lldb -- "$APP_BUNDLE/Contents/MacOS/Draft" ;;
    --logs) open -n "$APP_BUNDLE"; /usr/bin/log stream --info --style compact --predicate 'process == "Draft"' ;;
    --telemetry) open -n "$APP_BUNDLE"; /usr/bin/log stream --info --style compact --predicate 'subsystem == "com.gabrielemonni.draft"' ;;
    *) echo "Usage: $0 [--build-only|--verify|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac
