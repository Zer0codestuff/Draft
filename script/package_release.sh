#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

[[ "$(uname -m)" == "arm64" ]] || { echo "Build the Apple Silicon release on an arm64 Mac." >&2; exit 1; }
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
NAME="Draft-${VERSION}-arm64"
APP_BUNDLE="$ROOT_DIR/dist/Draft.app"
DMG="$ROOT_DIR/dist/${NAME}.dmg"
CHECKSUM="$ROOT_DIR/dist/${NAME}.dmg.sha256"
[[ ! -e "$DMG" ]] || { echo "Release image already exists: $DMG. Move it before packaging again." >&2; exit 1; }

./script/setup_runtime.sh --portable
DRAFT_RUNTIME_BUILD="$ROOT_DIR/.runtime/release-build" ./script/build_and_run.sh --build-only --configuration release

for executable in "$APP_BUNDLE/Contents/MacOS/Draft" "$APP_BUNDLE/Contents/Resources/Runtime/llama-server"; do
    [[ "$(lipo -archs "$executable")" == "arm64" ]] || { echo "Unexpected architecture: $executable" >&2; exit 1; }
    MINIMUM="$(vtool -show-build "$executable" | awk '/minos/ { print $2; exit }')"
    awk -v minimum="$MINIMUM" 'BEGIN { if (minimum == "" || minimum + 0 > 14.0) exit 1 }' || {
        echo "Binary requires macOS $MINIMUM, newer than the declared macOS 14 target: $executable" >&2; exit 1;
    }
    otool -L "$executable" | awk 'NR > 1 { if ($1 !~ /^\/System\// && $1 !~ /^\/usr\/lib\//) exit 1 }' || {
        echo "Non-system library dependency in $executable" >&2; exit 1;
    }
    codesign --verify --strict --verbose=2 "$executable"
done
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

STAGING="$(mktemp -d "$ROOT_DIR/dist/.dmg-stage.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
ditto "$APP_BUNDLE" "$STAGING/Draft.app"
ln -s /Applications "$STAGING/Applications"
cp docs/installation.md "$STAGING/READ ME.txt"
cp LICENSE THIRD_PARTY_NOTICES.md "$STAGING/"
hdiutil create -volname "Draft $VERSION" -srcfolder "$STAGING" -format UDZO -ov "$DMG"
hdiutil verify "$DMG"
(cd "$ROOT_DIR/dist" && shasum -a 256 "${NAME}.dmg" > "${NAME}.dmg.sha256")
echo "Release image: $DMG"
echo "Checksum: $CHECKSUM"
