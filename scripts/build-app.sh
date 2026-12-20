#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="BarTidy"
BUILD_CONFIG="release"
UNIVERSAL=false
APP_VERSION="${APP_VERSION:-}"
APP_BUILD="${APP_BUILD:-}"

for arg in "$@"; do
    case "$arg" in
        --universal) UNIVERSAL=true ;;
        debug|release) BUILD_CONFIG="$arg" ;;
        --help|-h)
            echo "Usage: $0 [release|debug] [--universal]"
            echo "Env:   APP_VERSION=0.1.0 APP_BUILD=1 SIGN_IDENTITY=\"...\""
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"

cd "$ROOT_DIR"

if [[ "$UNIVERSAL" == true ]]; then
    echo "==> Building $APP_NAME ($BUILD_CONFIG, Universal: arm64 + x86_64 via lipo)..."
    # Separate scratch paths: newer SwiftPM puts both slices in the same bin dir otherwise,
    # and the second build silently overwrites the first.
    ARM64_SCRATCH="$ROOT_DIR/.build/universal-arm64"
    X64_SCRATCH="$ROOT_DIR/.build/universal-x86_64"
    swift build -c "$BUILD_CONFIG" --triple arm64-apple-macosx14.0 --scratch-path "$ARM64_SCRATCH"
    swift build -c "$BUILD_CONFIG" --triple x86_64-apple-macosx14.0 --scratch-path "$X64_SCRATCH"
    ARM64_BIN="$(swift build -c "$BUILD_CONFIG" --triple arm64-apple-macosx14.0 --scratch-path "$ARM64_SCRATCH" --show-bin-path)/$APP_NAME"
    X64_BIN="$(swift build -c "$BUILD_CONFIG" --triple x86_64-apple-macosx14.0 --scratch-path "$X64_SCRATCH" --show-bin-path)/$APP_NAME"
    if [[ ! -x "$ARM64_BIN" || ! -x "$X64_BIN" ]]; then
        echo "Error: missing slice binaries ($ARM64_BIN / $X64_BIN)" >&2
        exit 1
    fi
else
    echo "==> Building $APP_NAME ($BUILD_CONFIG, native arch)..."
    swift build -c "$BUILD_CONFIG"
    BIN_DIR="$(swift build -c "$BUILD_CONFIG" --show-bin-path)"
    BIN_PATH="$BIN_DIR/$APP_NAME"
    if [[ ! -x "$BIN_PATH" ]]; then
        echo "Error: executable not found at $BIN_PATH" >&2
        exit 1
    fi
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
if [[ "$UNIVERSAL" == true ]]; then
    lipo -create "$ARM64_BIN" "$X64_BIN" -output "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
else
    cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
fi
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Inject version metadata when provided (e.g. from GitHub Release tag)
if [[ -n "$APP_VERSION" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$APP_BUNDLE/Contents/Info.plist"
fi
if [[ -n "$APP_BUILD" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $APP_BUILD" "$APP_BUNDLE/Contents/Info.plist"
fi

# Auto-select signing identity
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    # Prefer Developer ID: its designated requirement (team + bundle ID) stays the same across rebuilds,
    # so Accessibility / Screen Recording grants survive reinstalls.
    DEVELOPER_ID="$(security find-identity -v -p codesigning "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | awk -F'"' '/Developer ID Application:/ {print $2; exit}')"
    if [[ -n "$DEVELOPER_ID" ]]; then
        SIGN_IDENTITY="$DEVELOPER_ID"
    elif security find-identity -p codesigning "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | grep -q "BarTidy Local Dev"; then
        SIGN_IDENTITY="BarTidy Local Dev"
    else
        SIGN_IDENTITY="-"
    fi
fi

echo "==> Signing with identity: $SIGN_IDENTITY..."
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP_BUNDLE"
elif [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]; then
    # Notarization requires the hardened runtime and a secure timestamp.
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
    # Self-signed identities otherwise get "certificate root", which is stable but not the
    # identifier + certificate leaf requirement used for local rebuilds.
    BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Contents/Info.plist")"
    CERT_HASH="$(security find-certificate -c "$SIGN_IDENTITY" -Z "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | awk '/SHA-1 hash:/ {print tolower($3); exit}')"
    if [[ -n "$BUNDLE_ID" && -n "$CERT_HASH" ]]; then
        LOCAL_REQ="designated => identifier \"$BUNDLE_ID\" and certificate leaf = H\"$CERT_HASH\""
        # Hardened runtime blocks MenuBarAgent's group-container preferences, so local
        # rebuilds sign without it. The designated requirement stays identifier + leaf.
        codesign --force --deep --sign "$SIGN_IDENTITY" -r="$LOCAL_REQ" "$APP_BUNDLE"
    else
        codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE" 2>/dev/null || \
        codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
    fi
fi

codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Done: $APP_BUNDLE"
lipo -info "$APP_BUNDLE/Contents/MacOS/$APP_NAME" || true
