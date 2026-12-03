#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="BarTidy"
UNIVERSAL=false

for arg in "$@"; do
    case "$arg" in
        --universal) UNIVERSAL=true ;;
        --help|-h)
            echo "Usage: $0 [--universal]"
            echo "Env:   APP_VERSION=0.1.0 APP_BUILD=1 SIGN_IDENTITY=\"...\""
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

# Build .app bundle first
if [[ "$UNIVERSAL" == true ]]; then
    "$ROOT_DIR/scripts/build-app.sh" release --universal
    ARCH_LABEL="universal"
else
    "$ROOT_DIR/scripts/build-app.sh" release
    ARCH_LABEL="$(uname -m)"
fi

DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist")"
DMG_NAME="${APP_NAME}-${VERSION}-macos-${ARCH_LABEL}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"

STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGING_DIR"' EXIT

echo "==> Staging DMG contents..."
cp -R "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "==> Creating compressed installer DMG: $DMG_PATH..."
rm -f "$DMG_PATH"
hdiutil create \
    -volname "$APP_NAME $VERSION" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_PATH"

echo "==> Generating SHA256SUMS.txt..."
(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" > SHA256SUMS.txt
)

echo "==> DMG ready:"
ls -lh "$DMG_PATH" "$DIST_DIR/SHA256SUMS.txt"
cat "$DIST_DIR/SHA256SUMS.txt"
