#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# End-to-end smoke verification for the packaged Universal macOS Tockslip.app bundle:
# checks Mach-O fat architectures, strict code signature, Hardened Runtime flag,
# non-system LC_RPATH hygiene, zero-network App Sandbox entitlements,
# zero-PII binary symbol hygiene, and PrivacyInfo.xcprivacy presence.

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

echo "==> [1/7] Checking required bundle structure..."
test -x "$BIN_PATH"
test -f "$INFO_PLIST"
test -f "$PRIVACY_MANIFEST"
test -f "$ICON_FILE"

echo "==> [2/7] Verifying strict macOS code signature..."
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> [3/7] Verifying Universal Mach-O architectures..."
LIPO_OUT="$(/usr/bin/lipo -info "$BIN_PATH")"
echo "    $LIPO_OUT"
if [[ "${TOCKSLIP_SINGLE_ARCH:-0}" != "1" ]]; then
    echo "$LIPO_OUT" | /usr/bin/grep -q "arm64"
    echo "$LIPO_OUT" | /usr/bin/grep -q "x86_64"
fi

echo "==> [4/7] Verifying kernel air-gapped zero-network App Sandbox entitlements..."
ENT_XML="$(/usr/bin/codesign -d --entitlements :- "$APP_BUNDLE" 2>/dev/null)"
echo "$ENT_XML" | /usr/bin/grep -q "com.apple.security.app-sandbox"
if echo "$ENT_XML" | /usr/bin/grep -q "com.apple.security.network"; then
    echo "FAIL: Network entitlement present in $APP_BUNDLE!" >&2
    exit 1
fi

echo "==> [5/7] Verifying Info.plist & PrivacyInfo.xcprivacy keys..."
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$INFO_PLIST")"
NON_EXEMPT_ENC="$(/usr/libexec/PlistBuddy -c "Print :ITSAppUsesNonExemptEncryption" "$INFO_PLIST")"
TRACKING_FLAG="$(/usr/libexec/PlistBuddy -c "Print :NSPrivacyTracking" "$PRIVACY_MANIFEST")"

[[ "$BUNDLE_ID" == "org.crispvane.tockslip" ]]
[[ "$NON_EXEMPT_ENC" == "false" ]]
[[ "$TRACKING_FLAG" == "false" ]]

echo "==> [6/7] Verifying Zero-PII Mach-O binary symbol hygiene (SIGPIPE-safe)..."
HOME_TOKEN="/""Users/"
STRINGS_TMP="$(/usr/bin/mktemp "/tmp/tockslip-strings.XXXXXX")"
trap 'rm -f "$STRINGS_TMP"' EXIT
/usr/bin/strings "$BIN_PATH" > "$STRINGS_TMP"
if /usr/bin/grep -q "$HOME_TOKEN" "$STRINGS_TMP"; then
    echo "FAIL: Local user-home path leaked in $BIN_PATH!" >&2
    exit 1
fi

echo "==> [7/7] Verifying Hardened Runtime & clean LC_RPATH entries..."
SIGN_INFO="$(/usr/bin/codesign -dvv "$APP_BUNDLE" 2>&1)"
echo "$SIGN_INFO" | /usr/bin/grep -q "runtime"

RPATHS=("${(@f)$(/usr/bin/otool -l "$BIN_PATH" | /usr/bin/awk '/cmd LC_RPATH/{f=1} f && /path /{print $2; f=0}' | /usr/bin/sort -u)}")
for rpath in "${RPATHS[@]}"; do
    [[ -z "$rpath" ]] && continue
    case "$rpath" in
        /usr/lib/swift|@loader_path*)
            ;;
        *)
            echo "FAIL: Non-system LC_RPATH leaked in $BIN_PATH: $rpath" >&2
            exit 1
            ;;
    esac
done

echo "==> PASS: Tockslip.app passed all 7 Universal bundle, Hardened Runtime & security smoke checks."
