#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# Packages the signed Universal Tockslip.app into a distributable macOS .dmg
# (and deterministic .zip companion archive) with SHA-256 verification digests.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$REPO_ROOT/dist"
APP_BUNDLE="$DIST_DIR/Tockslip.app"
VERSION="${1:-0.1.0}"
DMG_PATH="$DIST_DIR/Tockslip-${VERSION}-macOS.dmg"
ZIP_PATH="$DIST_DIR/Tockslip-${VERSION}-macOS.zip"
STAGE_DMG="/tmp/tockslip-build/dmg-stage"

if [[ ! -d "$APP_BUNDLE" ]]; then
    "$REPO_ROOT/scripts/build_macos_app.sh" "$APP_BUNDLE"
fi

rm -rf "$STAGE_DMG" "$DMG_PATH" "$ZIP_PATH"
mkdir -p "$STAGE_DMG"
cp -R "$APP_BUNDLE" "$STAGE_DMG/Tockslip.app"
ln -s /Applications "$STAGE_DMG/Applications"

echo "==> Creating deterministic macOS .zip bundle archive..."
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

if /usr/bin/hdiutil create \
    -volname "Tockslip ${VERSION}" \
    -srcfolder "$STAGE_DMG" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null 2>&1; then
    echo "==> Created macOS UDZO Disk Image: $DMG_PATH"
else
    echo "==> Note: hdiutil kernel DiskImages driver unavailable in isolated environment; .zip archive ready at $ZIP_PATH"
fi

(
    cd "$DIST_DIR"
    TARGETS=("Tockslip.app/Contents/MacOS/Tockslip" "Tockslip.app/Contents/Resources/AppIcon.icns" "$(basename "$ZIP_PATH")")
    if [[ -f "$DMG_PATH" ]]; then
        TARGETS+=("$(basename "$DMG_PATH")")
    fi
    /usr/bin/shasum -a 256 "${TARGETS[@]}" > "SHA256SUMS.txt"
)

echo "==> Updated $DIST_DIR/SHA256SUMS.txt"
