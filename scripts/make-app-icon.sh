#!/usr/bin/env bash
# Builds Resources/AppIcon.icns and the README picture from Resources/AppIcon.svg. Run it after changing the SVG.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
ICONSET="$WORK_DIR/AppIcon.iconset"
mkdir "$ICONSET"

outputs=("512=$ROOT_DIR/docs/images/app-icon.png")
for size in 16 32 128 256 512; do
    outputs+=("$size=$ICONSET/icon_${size}x${size}.png" "$((size * 2))=$ICONSET/icon_${size}x${size}@2x.png")
done
swift "$ROOT_DIR/scripts/render-app-icon.swift" "$ROOT_DIR/Resources/AppIcon.svg" "${outputs[@]}"
iconutil -c icns "$ICONSET" -o "$ROOT_DIR/Resources/AppIcon.icns"
echo "==> Resources/AppIcon.icns"
