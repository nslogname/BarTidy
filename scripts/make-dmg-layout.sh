#!/usr/bin/env bash
# Regenerate the look of the installer window: Resources/dmg/background.tiff and Resources/dmg/DS_Store.
# Only needed after changing draw-dmg-background.swift or the positions below; build-dmg.sh uses the committed files.
# Needs python3 and network access, for dmgbuild in a temporary folder.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT_DIR/Resources/dmg"
WORK_DIR="$(mktemp -d)"
MOUNT_DIR="$WORK_DIR/mount"
trap 'hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || true; rm -rf "$WORK_DIR"' EXIT

mkdir -p "$OUT_DIR" "$MOUNT_DIR" "$WORK_DIR/BarTidy.app"
swift "$ROOT_DIR/scripts/draw-dmg-background.swift" "$OUT_DIR/background.tiff"

python3 -I -m venv "$WORK_DIR/venv"
"$WORK_DIR/venv/bin/pip" install --quiet --disable-pip-version-check dmgbuild==2.0.0

# Positions are icon centers from the top left. Hidden files go below the window, for people who show them in Finder.
cat > "$WORK_DIR/settings.py" <<PY
files = ["$WORK_DIR/BarTidy.app"]
symlinks = {"Applications": "/Applications"}
background = "$OUT_DIR/background.tiff"
window_rect = ((240, 240), (640, 432))
default_view = "icon-view"
icon_size = 128
text_size = 13
icon_locations = {
    "BarTidy.app": (170, 220),
    "Applications": (470, 220),
    ".background.tiff": (120, 760),
    ".VolumeIcon.icns": (320, 760),
    ".DS_Store": (520, 760),
    ".fseventsd": (120, 960),
}
PY
"$WORK_DIR/venv/bin/dmgbuild" -s "$WORK_DIR/settings.py" BarTidy "$WORK_DIR/layout.dmg"

hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT_DIR" "$WORK_DIR/layout.dmg" -quiet
cp "$MOUNT_DIR/.DS_Store" "$OUT_DIR/DS_Store"
echo "==> Installer window layout written to $OUT_DIR"
