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
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$APP_BUNDLE/Contents/Frameworks"
if [[ "$UNIVERSAL" == true ]]; then
    lipo -create "$ARM64_BIN" "$X64_BIN" -output "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
    BIN_DIR="$(dirname "$ARM64_BIN")"
    ARTIFACTS_DIR="$ARM64_SCRATCH/artifacts"
else
    cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
    ARTIFACTS_DIR="$ROOT_DIR/.build/artifacts"
fi
# Sparkle ships as a Universal framework. Its XPC services only serve sandboxed apps, so they are left out.
SPARKLE_FRAMEWORK="$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$SPARKLE_FRAMEWORK"
rm -rf "$SPARKLE_FRAMEWORK/XPCServices" "$SPARKLE_FRAMEWORK/Versions/B/XPCServices"
cp "$ARTIFACTS_DIR/sparkle/Sparkle/LICENSE" "$APP_BUNDLE/Contents/Resources/Sparkle-LICENSE.txt"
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
SIGN_FLAGS=(--force)
if [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]; then
    # Notarization requires the hardened runtime and a secure timestamp. Other identities have no team ID,
    # so the hardened runtime would refuse to load Sparkle.framework.
    SIGN_FLAGS+=(--options runtime --timestamp)
fi
# Inside out: a bundle's signature covers the signatures of the code nested in it.
for code in "$SPARKLE_FRAMEWORK/Versions/B/Autoupdate" "$SPARKLE_FRAMEWORK/Versions/B/Updater.app" "$SPARKLE_FRAMEWORK" "$APP_BUNDLE"; do
    codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_IDENTITY" "$code"
done

codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Done: $APP_BUNDLE"
lipo -info "$APP_BUNDLE/Contents/MacOS/$APP_NAME" || true
