#!/usr/bin/env bash
# Sign the release DMG for the in-app updater and write dist/appcast.xml, which describes only this release.
# Usage: ./scripts/make-appcast.sh   (after notarize.sh, because stapling changes the DMG)
# The private key comes from SPARKLE_PRIVATE_KEY, or else from the login keychain (account "BarTidy").
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="BarTidy"
REPO_URL="https://github.com/nslogname/BarTidy"
KEY_ACCOUNT="BarTidy"

cd "$ROOT_DIR"

PLIST="dist/$APP_NAME.app/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")"
PUBLIC_KEY="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$PLIST")"
DMG_NAME="${APP_NAME}-${VERSION}-macos-universal.dmg"
DMG_PATH="dist/$DMG_NAME"
if [[ ! -f "$DMG_PATH" ]]; then
    echo "Error: DMG not found at $DMG_PATH" >&2
    exit 1
fi

swift package resolve
SIGN_UPDATE="$ROOT_DIR/.build/artifacts/sparkle/Sparkle/bin/sign_update"

echo "==> Signing $DMG_NAME for the in-app updater..."
if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    SIGNATURE="$(printf '%s' "$SPARKLE_PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - -p "$DMG_PATH")"
else
    SIGNATURE="$("$SIGN_UPDATE" --account "$KEY_ACCOUNT" -p "$DMG_PATH")"
fi

# A key that does not match the one in the app would make every installed copy reject the update.
VERIFY_SCRIPT="$(mktemp -d)/verify.swift"
trap 'rm -rf "$(dirname "$VERIFY_SCRIPT")"' EXIT
cat > "$VERIFY_SCRIPT" <<'SWIFT'
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard let key = Data(base64Encoded: arguments[1]), let signature = Data(base64Encoded: arguments[2]),
      let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
      let file = try? Data(contentsOf: URL(fileURLWithPath: arguments[3])),
      publicKey.isValidSignature(signature, for: file) else {
    exit(1)
}
SWIFT
if ! swift "$VERIFY_SCRIPT" "$PUBLIC_KEY" "$SIGNATURE" "$DMG_PATH"; then
    echo "Error: the signature does not match SUPublicEDKey in Info.plist; is SPARKLE_PRIVATE_KEY the right key?" >&2
    exit 1
fi

cat > dist/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>$APP_NAME</title>
        <item>
            <title>$VERSION</title>
            <sparkle:version>$BUILD</sparkle:version>
            <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
            <enclosure url="$REPO_URL/releases/download/v$VERSION/$DMG_NAME" length="$(stat -f %z "$DMG_PATH")" type="application/octet-stream" sparkle:edSignature="$SIGNATURE"/>
        </item>
    </channel>
</rss>
XML
xmllint --noout dist/appcast.xml

echo "==> Appcast ready: dist/appcast.xml"
