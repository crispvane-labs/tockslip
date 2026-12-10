#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# Optional off-repo Mac App Store / TestFlight for Mac `.pkg` packaging helper.
# Keeps all Apple Distribution certificates, Installer certificates, Team IDs,
# and `.provisionprofile` files strictly outside Git.
#
# Usage:
#   TOCKSLIP_MAS_APP_IDENTITY="Apple Distribution: <Your Name> (<TEAMID>)" \
#   TOCKSLIP_MAS_INSTALLER_IDENTITY="3rd Party Mac Developer Installer: <Your Name> (<TEAMID>)" \
#   TOCKSLIP_MAS_PROFILE="/path/to/Tockslip_Mac_App_Store.provisionprofile" \
#   TOCKSLIP_TEAM_ID="<TEAMID>" \
#   ./scripts/package_mas_pkg.sh 0.1.0

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${TOCKSLIP_DIST_DIR:-$REPO_ROOT/dist-mas}"
VERSION="${1:-0.1.0}"
BUNDLE_ID="org.crispvane.tockslip"
APP_BUNDLE="$DIST_DIR/Tockslip.app"
PKG_PATH="$DIST_DIR/Tockslip-${VERSION}-MAS.pkg"

if [[ -z "${TOCKSLIP_MAS_APP_IDENTITY:-}" ]]; then
    echo "ERROR: Set TOCKSLIP_MAS_APP_IDENTITY to your local 'Apple Distribution: ...' certificate identity." >&2
    exit 1
fi
if [[ -z "${TOCKSLIP_MAS_INSTALLER_IDENTITY:-}" ]]; then
    echo "ERROR: Set TOCKSLIP_MAS_INSTALLER_IDENTITY to your local '3rd Party Mac Developer Installer: ...' (or 'Mac Installer Distribution: ...') identity." >&2
    exit 1
fi
if [[ -z "${TOCKSLIP_MAS_PROFILE:-}" || ! -f "${TOCKSLIP_MAS_PROFILE}" ]]; then
    echo "ERROR: Set TOCKSLIP_MAS_PROFILE to a valid local Mac App Store '.provisionprofile' file." >&2
    exit 1
fi
if [[ -z "${TOCKSLIP_TEAM_ID:-}" ]]; then
    echo "ERROR: Set TOCKSLIP_TEAM_ID to your 10-character Apple Developer Team ID." >&2
    exit 1
fi

MAS_TMP="$(/usr/bin/mktemp -d "/tmp/tockslip-mas-build.XXXXXX")"
trap 'rm -rf "$MAS_TMP"' EXIT
mkdir -p "$DIST_DIR"

echo "==> [1/5] Building Universal Rust-FFI Tockslip.app into isolated MAS staging..."
TOCKSLIP_REQUIRE_RUST_FFI=1 \
TOCKSLIP_BUILD_SCRATCH="$MAS_TMP/scratch" \
    "$REPO_ROOT/scripts/build_macos_app.sh" "$APP_BUNDLE"

echo "==> [2/5] Embedding Mac App Store provisioning profile & generating temporary MAS entitlements..."
cp "$TOCKSLIP_MAS_PROFILE" "$APP_BUNDLE/Contents/embedded.provisionprofile"

MAS_ENTITLEMENTS="$MAS_TMP/MAS.entitlements"
cp "$REPO_ROOT/macos/App.entitlements" "$MAS_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string ${TOCKSLIP_TEAM_ID}.${BUNDLE_ID}" "$MAS_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string ${TOCKSLIP_TEAM_ID}" "$MAS_ENTITLEMENTS"

echo "==> [3/5] Signing Tockslip.app with Apple Distribution + MAS entitlements..."
/usr/bin/codesign --force --deep --options runtime --timestamp \
    --sign "$TOCKSLIP_MAS_APP_IDENTITY" \
    --entitlements "$MAS_ENTITLEMENTS" \
    "$APP_BUNDLE"
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> [4/5] Running 7-point bundle & zero-network security smoke test..."
"$REPO_ROOT/scripts/smoke_test_bundle.sh" "$APP_BUNDLE"

echo "==> [5/5] Building & verifying signed Mac App Store installer package (.pkg)..."
rm -f "$PKG_PATH"
/usr/bin/productbuild \
    --component "$APP_BUNDLE" /Applications \
    --sign "$TOCKSLIP_MAS_INSTALLER_IDENTITY" \
    "$PKG_PATH"
/usr/sbin/pkgutil --check-signature "$PKG_PATH"

(cd "$DIST_DIR" && /usr/bin/shasum -a 256 "$(basename "$PKG_PATH")" > "SHA256SUMS-MAS.txt")

echo "==> PASS: Signed Mac App Store / TestFlight package ready: $PKG_PATH"
echo "    Upload via Apple Transporter or: xcrun altool --upload-app -f \"$PKG_PATH\" -t macos --apiKey <KEY> --apiIssuer <ISSUER>"
echo "    Then review and manually click Submit for Review in App Store Connect."
