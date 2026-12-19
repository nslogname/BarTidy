#!/usr/bin/env bash
# Build a Developer ID signed, notarized and stapled Universal DMG.
# Usage: SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" ./scripts/notarize.sh
# Requires a notarytool keychain profile (default: BarTidy-notary, override with NOTARY_PROFILE).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="BarTidy"
NOTARY_PROFILE="${NOTARY_PROFILE:-BarTidy-notary}"

if [[ "${SIGN_IDENTITY:-}" != "Developer ID Application:"* ]]; then
    echo "Error: set SIGN_IDENTITY to a 'Developer ID Application: ...' identity" >&2
    exit 1
fi

cd "$ROOT_DIR"
export SIGN_IDENTITY

echo "==> Building signed Universal app and DMG..."
./scripts/build-dmg.sh --universal

APP_BUNDLE="dist/$APP_NAME.app"
codesign --verify --deep --strict "$APP_BUNDLE"
CODESIGN_INFO="$(codesign -dv --verbose=4 "$APP_BUNDLE" 2>&1)"
if [[ "$CODESIGN_INFO" != *"flags=0x10000(runtime)"* ]]; then
    echo "Error: hardened runtime is not enabled on $APP_BUNDLE" >&2
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist")"
DMG_PATH="dist/${APP_NAME}-${VERSION}-macos-universal.dmg"
if [[ ! -f "$DMG_PATH" ]]; then
    echo "Error: DMG not found at $DMG_PATH" >&2
    exit 1
fi

echo "==> Signing DMG..."
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"

echo "==> Submitting to Apple notary service (this can take several minutes)..."
SUBMIT_LOG="dist/notary-submit.log"
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$SUBMIT_LOG"
if ! grep -q "status: Accepted" "$SUBMIT_LOG"; then
    SUBMISSION_ID="$(awk '/id:/ {print $2; exit}' "$SUBMIT_LOG")"
    xcrun notarytool log "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" dist/notary-log.json || true
    echo "Error: notarization was not accepted; see dist/notary-log.json" >&2
    exit 1
fi

echo "==> Stapling notarization ticket..."
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl -a -t open --context context:primary-signature -vv "$DMG_PATH"

echo "==> Regenerating SHA256SUMS.txt (stapling changed the DMG)..."
(
    cd dist
    shasum -a 256 "$(basename "$DMG_PATH")" > SHA256SUMS.txt
    cat SHA256SUMS.txt
)

echo "==> Notarized DMG ready: $DMG_PATH"
