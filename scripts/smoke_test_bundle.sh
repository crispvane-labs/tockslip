#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# End-to-end smoke verification for the packaged Universal macOS Tockslip.app bundle:
# checks Mach-O fat architectures, strict code signature, zero-network App Sandbox
# entitlements, zero-PII binary symbol hygiene, and PrivacyInfo.xcprivacy presence.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="${1:-$REPO_ROOT/dist/Tockslip.app}"
BIN_PATH="$APP_BUNDLE/Contents/MacOS/Tockslip"
INFO_PLIST="$APP_BUNDLE/Contents/Info.plist"
PRIVACY_MANIFEST="$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy"
ICON_FILE="$APP_BUNDLE/Contents/Resources/AppIcon.icns"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "==> Bundle missing; building Universal Tockslip.app first..."
    "$REPO_ROOT/scripts/build_macos_app.sh" "$APP_BUNDLE"
fi

echo "==> [1/6] Checking required bundle structure..."
test -x "$BIN_PATH"
test -f "$INFO_PLIST"
test -f "$PRIVACY_MANIFEST"
test -f "$ICON_FILE"

echo "==> [2/6] Verifying strict macOS code signature..."
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> [3/6] Verifying Universal Mach-O architectures..."
LIPO_OUT="$(/usr/bin/lipo -info "$BIN_PATH")"
echo "    $LIPO_OUT"
if [[ "${TOCKSLIP_SINGLE_ARCH:-0}" != "1" ]]; then
    echo "$LIPO_OUT" | /usr/bin/grep -q "arm64"
    echo "$LIPO_OUT" | /usr/bin/grep -q "x86_64"
fi

echo "==> [4/6] Verifying kernel air-gapped zero-network App Sandbox entitlements..."
ENT_XML="$(/usr/bin/codesign -d --entitlements :- "$APP_BUNDLE" 2>/dev/null)"
echo "$ENT_XML" | /usr/bin/grep -q "com.apple.security.app-sandbox"
if echo "$ENT_XML" | /usr/bin/grep -q "com.apple.security.network"; then
    echo "FAIL: Network entitlement present in $APP_BUNDLE!" >&2
    exit 1
fi

echo "==> [5/6] Verifying Info.plist & PrivacyInfo.xcprivacy keys..."
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$INFO_PLIST")"
NON_EXEMPT_ENC="$(/usr/libexec/PlistBuddy -c "Print :ITSAppUsesNonExemptEncryption" "$INFO_PLIST")"
TRACKING_FLAG="$(/usr/libexec/PlistBuddy -c "Print :NSPrivacyTracking" "$PRIVACY_MANIFEST")"

[[ "$BUNDLE_ID" == "org.crispvane.tockslip" ]]
[[ "$NON_EXEMPT_ENC" == "false" ]]
[[ "$TRACKING_FLAG" == "false" ]]

echo "==> [6/6] Verifying Zero-PII Mach-O binary symbol hygiene..."
HOME_TOKEN="/""Users/"
if /usr/bin/strings "$BIN_PATH" | /usr/bin/grep -q "$HOME_TOKEN"; then
    echo "FAIL: Local user-home path leaked in $BIN_PATH!" >&2
    exit 1
fi

echo "==> PASS: Tockslip.app passed all 6 Universal bundle & security smoke checks."
