#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

# Warn if the local signing certificate is not yet trusted for Code Signing
if ! security find-identity -v -p codesigning "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | grep -q "BarTidy Local Dev"; then
    echo "Warning: 'BarTidy Local Dev' is not yet trusted for Code Signing." >&2
    echo "Run once to avoid macOS TCC re-authorization on rebuilds:" >&2
    echo "  security find-certificate -c \"BarTidy Local Dev\" -p ~/Library/Keychains/login.keychain-db > /tmp/bartidy-dev.cer && \\" >&2
    echo "  security add-trusted-cert -r trustRoot -p codeSign -k ~/Library/Keychains/login.keychain-db /tmp/bartidy-dev.cer && \\" >&2
    echo "  rm -f /tmp/bartidy-dev.cer" >&2
fi

./scripts/build-app.sh release

pkill -x BarTidy 2>/dev/null || true
# Wait for the old copy to exit; BarTidy refuses to start next to a running instance.
for _ in $(seq 1 50); do
    pgrep -x BarTidy >/dev/null || break
    sleep 0.1
done
rm -rf /Applications/BarTidy.app
cp -R "$ROOT_DIR/dist/BarTidy.app" /Applications/BarTidy.app
open /Applications/BarTidy.app

echo "==> Installed and launched /Applications/BarTidy.app"
codesign -dv -r- /Applications/BarTidy.app 2>&1 | grep -E "Authority=|designated =>" || true
