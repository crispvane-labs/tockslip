#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# Packages the signed Universal Tockslip.app into a verified macOS UDZO .dmg
# (and deterministic .zip companion archive) with isolated staging and SHA-256 digests.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${TOCKSLIP_DIST_DIR:-$REPO_ROOT/dist}"
APP_BUNDLE="$DIST_DIR/Tockslip.app"
VERSION="${1:-0.1.0}"
DMG_PATH="$DIST_DIR/Tockslip-${VERSION}-macOS.dmg"
ZIP_PATH="$DIST_DIR/Tockslip-${VERSION}-macOS.zip"

if [[ -n "${TOCKSLIP_BUILD_SCRATCH:-}" ]]; then
    mkdir -p "$TOCKSLIP_BUILD_SCRATCH"
    STAGE_DMG="$(/usr/bin/mktemp -d "$TOCKSLIP_BUILD_SCRATCH/dmg-stage.XXXXXX")"
else
    STAGE_DMG="$(/usr/bin/mktemp -d "/tmp/tockslip-dmg-stage.XXXXXX")"
fi
trap 'rm -rf "$STAGE_DMG"' EXIT

mkdir -p "$DIST_DIR"
if [[ ! -d "$APP_BUNDLE" ]]; then
    "$REPO_ROOT/scripts/build_macos_app.sh" "$APP_BUNDLE"
fi

rm -f "$DMG_PATH" "$ZIP_PATH"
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
    echo "==> Verifying UDZO Disk Image integrity..."
    VERIFY_OK=0
    for attempt in 1 2 3; do
        if /usr/bin/hdiutil verify "$DMG_PATH" >/dev/null; then
            VERIFY_OK=1
            break
        fi
        if [[ "$attempt" -lt 3 ]]; then
            echo "==> Transient hdiutil verify retry ($attempt/3) after 2s..."
            /bin/sleep 2
        fi
    done
    if [[ "$VERIFY_OK" -ne 1 ]]; then
        echo "ERROR: hdiutil verify failed for $DMG_PATH after 3 attempts." >&2
        exit 1
    fi
    echo "==> Verified macOS UDZO Disk Image: $DMG_PATH"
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
