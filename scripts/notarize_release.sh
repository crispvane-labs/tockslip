#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# Optional off-repo Apple Developer ID signing, notarization, and stapling helper.
# Keeps all Apple Developer IDs, Team IDs, certificates, and notarytool credentials
# strictly outside Git in the local macOS Keychain.
#
# One-time local Keychain profile setup (run outside Git):
#   xcrun notarytool store-credentials "tockslip-notary" \
#     --apple-id "<your-apple-id>" \
#     --team-id "<your-team-id>" \
#     --password "<app-specific-password>"
#
# Usage:
#   TOCKSLIP_CODESIGN_IDENTITY="Developer ID Application: <Your Name> (<TEAMID>)" \
#   TOCKSLIP_NOTARY_PROFILE="tockslip-notary" \
#   ./scripts/notarize_release.sh 0.1.0

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${TOCKSLIP_DIST_DIR:-$REPO_ROOT/dist}"
VERSION="${1:-0.1.0}"
APP_BUNDLE="$DIST_DIR/Tockslip.app"
DMG_PATH="$DIST_DIR/Tockslip-${VERSION}-macOS.dmg"
ZIP_PATH="$DIST_DIR/Tockslip-${VERSION}-macOS.zip"

if [[ -z "${TOCKSLIP_CODESIGN_IDENTITY:-}" || "${TOCKSLIP_CODESIGN_IDENTITY}" == "-" ]]; then
    echo "ERROR: Set TOCKSLIP_CODESIGN_IDENTITY to a valid local 'Developer ID Application: ...' identity." >&2
    echo "       List available identities with: /usr/bin/security find-identity -v -p codesigning" >&2
    exit 1
fi

if [[ -z "${TOCKSLIP_NOTARY_PROFILE:-}" ]]; then
    echo "ERROR: Set TOCKSLIP_NOTARY_PROFILE to a local Keychain profile created via 'xcrun notarytool store-credentials'." >&2
    exit 1
fi

echo "==> [1/5] Building Universal Rust-FFI Tockslip.app signed with Developer ID + Hardened Runtime + Timestamp..."
TOCKSLIP_REQUIRE_RUST_FFI=1 \
TOCKSLIP_CODESIGN_IDENTITY="$TOCKSLIP_CODESIGN_IDENTITY" \
    "$REPO_ROOT/scripts/build_macos_app.sh" "$APP_BUNDLE"

echo "==> [2/5] Running 7-point bundle & security smoke test..."
"$REPO_ROOT/scripts/smoke_test_bundle.sh" "$APP_BUNDLE"

echo "==> [3/5] Packaging and verifying UDZO DMG..."
TOCKSLIP_DIST_DIR="$DIST_DIR" "$REPO_ROOT/scripts/package_dmg.sh" "$VERSION"

if [[ ! -f "$DMG_PATH" ]]; then
    echo "ERROR: Expected DMG not found at $DMG_PATH" >&2
    exit 1
fi

echo "==> Signing UDZO DMG container with Developer ID + secure timestamp..."
/usr/bin/codesign --force --timestamp --sign "$TOCKSLIP_CODESIGN_IDENTITY" "$DMG_PATH"

echo "==> [4/5] Submitting DMG to Apple Notary Service (profile: $TOCKSLIP_NOTARY_PROFILE)..."
/usr/bin/xcrun notarytool submit "$DMG_PATH" \
    --keychain-profile "$TOCKSLIP_NOTARY_PROFILE" \
    --wait

echo "==> [5/5] Stapling notarization ticket & verifying Gatekeeper assessment..."
/usr/bin/xcrun stapler staple "$DMG_PATH"
/usr/bin/xcrun stapler validate "$DMG_PATH"
/usr/bin/hdiutil verify "$DMG_PATH" >/dev/null
/usr/sbin/spctl -a -vv -t open --context context:primary-signature "$DMG_PATH"

echo "==> Refreshing SHA256SUMS.txt after stapling..."
(
    cd "$DIST_DIR"
    TARGETS=("Tockslip.app/Contents/MacOS/Tockslip" "Tockslip.app/Contents/Resources/AppIcon.icns" "$(basename "$ZIP_PATH")" "$(basename "$DMG_PATH")")
    /usr/bin/shasum -a 256 "${TARGETS[@]}" > "SHA256SUMS.txt"
)

echo "==> PASS: Notarized, stapled, Gatekeeper-verified DMG ready at: $DMG_PATH"
