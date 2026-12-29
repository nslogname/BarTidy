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

WORK_DIR="$(mktemp -d)"
STAGING_DIR="$WORK_DIR/staging"
MOUNT_DIR="$WORK_DIR/mount"
trap 'hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || true; rm -rf "$WORK_DIR"' EXIT
mkdir -p "$STAGING_DIR" "$MOUNT_DIR"

echo "==> Staging DMG contents..."
cp -R "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"
# Background, icon positions and volume icon of the installer window; see make-dmg-layout.sh.
cp "$ROOT_DIR/Resources/dmg/background.tiff" "$STAGING_DIR/.background.tiff"
cp "$ROOT_DIR/Resources/dmg/DS_Store" "$STAGING_DIR/.DS_Store"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$STAGING_DIR/.VolumeIcon.icns"

echo "==> Creating compressed installer DMG: $DMG_PATH..."
rm -f "$DMG_PATH"
# The saved layout finds its background through the volume name, so the name stays the same in every version.
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDRW \
    "$WORK_DIR/writable.dmg"
# The flag that makes Finder use .VolumeIcon.icns can only be set on the mounted volume.
hdiutil attach -nobrowse -mountpoint "$MOUNT_DIR" "$WORK_DIR/writable.dmg" -quiet
xcrun SetFile -a C "$MOUNT_DIR"
hdiutil detach "$MOUNT_DIR" -quiet
hdiutil convert "$WORK_DIR/writable.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"

echo "==> Generating SHA256SUMS.txt..."
(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" > SHA256SUMS.txt
)

echo "==> DMG ready:"
ls -lh "$DMG_PATH" "$DIST_DIR/SHA256SUMS.txt"
cat "$DIST_DIR/SHA256SUMS.txt"
