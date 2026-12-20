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
# The signed entitlements must be EXACTLY the minimal allowlist below, each set to true. Checking
# only for the sandbox key's name (not its value) or only for "network" keys would let a build
# with the sandbox switched off, or with get-task-allow / disable-library-validation /
# temporary-exception / device / personal-information entitlements, pass as "air-gapped".
ENT_TMP="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/tockslip-smoke.XXXXXX")"
trap 'rm -rf "$ENT_TMP"' EXIT
ENT_PLIST="$ENT_TMP/entitlements.plist"
/usr/bin/codesign -d --entitlements - --xml "$APP_BUNDLE" > "$ENT_PLIST" 2>/dev/null
/usr/bin/plutil -lint "$ENT_PLIST" >/dev/null
ALLOWED_ENTITLEMENTS=(
    "com.apple.security.app-sandbox"
    "com.apple.security.files.bookmarks.app-scope"
    "com.apple.security.files.user-selected.read-write"
)
ENT_KEYS=("${(@f)$(/usr/bin/plutil -convert xml1 -o - "$ENT_PLIST" | /usr/bin/sed -n 's:.*<key>\(.*\)</key>.*:\1:p' | /usr/bin/sort -u)}")
for ent_key in "${ENT_KEYS[@]}"; do
    [[ -z "$ent_key" ]] && continue
    if (( ! ${ALLOWED_ENTITLEMENTS[(Ie)$ent_key]} )); then
        echo "FAIL: Unexpected entitlement in $APP_BUNDLE: $ent_key" >&2
        exit 1
    fi
done
for ent_key in "${ALLOWED_ENTITLEMENTS[@]}"; do
    ent_val="$(/usr/libexec/PlistBuddy -c "Print :$ent_key" "$ENT_PLIST" 2>/dev/null || true)"
    if [[ "$ent_val" != "true" ]]; then
        echo "FAIL: Required entitlement $ent_key is not enabled (value: '${ent_val:-missing}')." >&2
        exit 1
    fi
done
echo "    Entitlements: exactly ${#ALLOWED_ENTITLEMENTS[@]} allowlisted keys, all true; no network or exception entitlements."

echo "==> [5/7] Verifying Info.plist & PrivacyInfo.xcprivacy keys..."
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$INFO_PLIST")"
NON_EXEMPT_ENC="$(/usr/libexec/PlistBuddy -c "Print :ITSAppUsesNonExemptEncryption" "$INFO_PLIST")"
TRACKING_FLAG="$(/usr/libexec/PlistBuddy -c "Print :NSPrivacyTracking" "$PRIVACY_MANIFEST")"

[[ "$BUNDLE_ID" == "org.crispvane.tockslip" ]]
[[ "$NON_EXEMPT_ENC" == "false" ]]
[[ "$TRACKING_FLAG" == "false" ]]

# The bundled version must be a real release version and match the checked-in Info.plist (or the
# explicit TOCKSLIP_VERSION stamp), so a stale placeholder version can never ship unnoticed.
BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST")"
EXPECTED_VERSION="${TOCKSLIP_VERSION:-$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$REPO_ROOT/macos/Info.plist")}"
if [[ ! "$BUNDLE_VERSION" =~ '^[0-9]+(\.[0-9]+){0,2}$' || "$BUNDLE_VERSION" != "$EXPECTED_VERSION" ]]; then
    echo "FAIL: Bundle version '$BUNDLE_VERSION' does not match expected '$EXPECTED_VERSION'." >&2
    exit 1
fi
echo "    Bundle version: $BUNDLE_VERSION"

echo "==> [6/7] Verifying Zero-PII Mach-O binary symbol hygiene (SIGPIPE-safe)..."
# Scan every file in the bundle (not just the main executable), in both ASCII and UTF-16, for
# home-directory paths on any OS and for the building account's own login name.
HOME_TOKEN="/""Users/"
LINUX_HOME_TOKEN="/""home/"
BUILD_USER="$(/usr/bin/id -un)"
STRINGS_TMP="$ENT_TMP/strings.txt"
: > "$STRINGS_TMP"
while IFS= read -r -d '' bundle_file; do
    /usr/bin/strings -a "$bundle_file" >> "$STRINGS_TMP" 2>/dev/null || true
    /usr/bin/strings -a -e l "$bundle_file" >> "$STRINGS_TMP" 2>/dev/null || true
done < <(/usr/bin/find "$APP_BUNDLE" -type f -print0)
if /usr/bin/grep -q -e "$HOME_TOKEN" -e "$LINUX_HOME_TOKEN" "$STRINGS_TMP"; then
    echo "FAIL: Local user-home path leaked inside $APP_BUNDLE!" >&2
    exit 1
fi
if [[ ${#BUILD_USER} -ge 4 && "$BUILD_USER" != "root" && "$BUILD_USER" != "runner" ]] \
    && /usr/bin/grep -q -i -F -e "$BUILD_USER" "$STRINGS_TMP"; then
    echo "FAIL: Building account's login name leaked inside $APP_BUNDLE!" >&2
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
