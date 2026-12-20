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
VERSION="${1:-}"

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

# Default the artifact version to the version actually stamped in the bundle, so a package can
# never be labelled with a version different from the app inside it by accident.
if [[ -z "$VERSION" ]]; then
    VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_BUNDLE/Contents/Info.plist")"
fi
if [[ ! "$VERSION" =~ '^[A-Za-z0-9][A-Za-z0-9._-]*$' ]]; then
    echo "ERROR: version label '$VERSION' may only contain letters, digits, '.', '_' and '-'." >&2
    exit 1
fi
DMG_PATH="$DIST_DIR/Tockslip-${VERSION}-macOS.dmg"
ZIP_PATH="$DIST_DIR/Tockslip-${VERSION}-macOS.zip"

# Never package a bundle whose signature does not verify.
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

rm -f "$DMG_PATH" "$ZIP_PATH"
/usr/bin/ditto "$APP_BUNDLE" "$STAGE_DMG/Tockslip.app"
/usr/bin/codesign --verify --deep --strict "$STAGE_DMG/Tockslip.app"
ln -s /Applications "$STAGE_DMG/Applications"

echo "==> Creating deterministic macOS .zip bundle archive..."
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

HDIUTIL_LOG="$STAGE_DMG.hdiutil.log"
trap 'rm -rf "$STAGE_DMG" "$HDIUTIL_LOG"' EXIT
if /usr/bin/hdiutil create \
    -volname "Tockslip ${VERSION}" \
    -srcfolder "$STAGE_DMG" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >"$HDIUTIL_LOG" 2>&1; then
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
    # A missing .dmg must never look like a successful release. Show why hdiutil failed and stop,
    # unless the caller explicitly accepts a .zip-only package (e.g. a container without the
    # DiskImages driver) by setting TOCKSLIP_ALLOW_ZIP_ONLY=1.
    rm -f "$DMG_PATH"
    echo "ERROR: hdiutil could not create $DMG_PATH:" >&2
    /bin/cat "$HDIUTIL_LOG" >&2 || true
    if [[ "${TOCKSLIP_ALLOW_ZIP_ONLY:-0}" != "1" ]]; then
        echo "       Set TOCKSLIP_ALLOW_ZIP_ONLY=1 to accept the .zip archive alone." >&2
        exit 1
    fi
    echo "==> TOCKSLIP_ALLOW_ZIP_ONLY=1: continuing with the .zip archive only: $ZIP_PATH"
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
