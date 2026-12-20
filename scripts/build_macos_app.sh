#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# Reproducible offline Universal (arm64 + x86_64) macOS .app bundle builder with
# zero-metadata AppIcon.icns, non-system LC_RPATH stripping, Hardened Runtime +
# zero-network App Sandbox code signing, and SHA-256 checksums.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH_ROOT="${TOCKSLIP_BUILD_SCRATCH:-/tmp/tockslip-build}"
APP_OUT_DIR="${1:-$REPO_ROOT/dist/Tockslip.app}"

# The scratch root is wiped and re-created below (`rm -rf "$STAGE_SRC"`), and its default lives in
# a world-writable directory. Refuse to follow a symlink or to reuse a directory owned by another
# user, so a pre-planted path can never redirect the wipe or the build inputs.
if [[ -L "$SCRATCH_ROOT" ]]; then
    echo "ERROR: build scratch path is a symbolic link; refusing to use it: $SCRATCH_ROOT" >&2
    exit 1
fi
if [[ -e "$SCRATCH_ROOT" && ! -O "$SCRATCH_ROOT" ]]; then
    echo "ERROR: build scratch path is owned by another user; refusing to use it: $SCRATCH_ROOT" >&2
    exit 1
fi

mkdir -p "$SCRATCH_ROOT/clang-cache" "$SCRATCH_ROOT/module-cache" "$SCRATCH_ROOT/swiftpm-config" "$SCRATCH_ROOT/swiftpm-security"
export CLANG_MODULE_CACHE_PATH="$SCRATCH_ROOT/clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$SCRATCH_ROOT/module-cache"

SWIFT_EXTRA_FLAGS=(
    --config-path "$SCRATCH_ROOT/swiftpm-config"
    --security-path "$SCRATCH_ROOT/swiftpm-security"
    -Xswiftc -module-cache-path
    -Xswiftc "$SCRATCH_ROOT/module-cache"
)

echo "==> Staging clean-path zero-PII source snapshot..."
STAGE_SRC="$SCRATCH_ROOT/tockslip"
rm -rf "$STAGE_SRC"
mkdir -p "$STAGE_SRC"
cp -R "$REPO_ROOT/Package.swift" "$REPO_ROOT/Sources" "$REPO_ROOT/Tests" "$REPO_ROOT/core" "$REPO_ROOT/macos" "$STAGE_SRC/"

ARCH_FLAGS=(--arch arm64 --arch x86_64)
if [[ "${TOCKSLIP_SINGLE_ARCH:-0}" == "1" ]]; then
    ARCH_FLAGS=()
fi

RUST_FFI_LINKED=0
if command -v cargo >/dev/null 2>&1; then
    echo "==> Building portable Rust core staticlib (tockslip-core)..."
    if [[ "${#ARCH_FLAGS[@]}" -gt 0 ]] && command -v rustup >/dev/null 2>&1 \
        && rustup target list --installed | grep -q "aarch64-apple-darwin" \
        && rustup target list --installed | grep -q "x86_64-apple-darwin"; then
        CARGO_TARGET_DIR="$SCRATCH_ROOT/cargo-target" \
            cargo build --manifest-path "$STAGE_SRC/core/Cargo.toml" --release --locked --target aarch64-apple-darwin
        CARGO_TARGET_DIR="$SCRATCH_ROOT/cargo-target" \
            cargo build --manifest-path "$STAGE_SRC/core/Cargo.toml" --release --locked --target x86_64-apple-darwin
        /usr/bin/lipo -create \
            "$SCRATCH_ROOT/cargo-target/aarch64-apple-darwin/release/libtockslip_core.a" \
            "$SCRATCH_ROOT/cargo-target/x86_64-apple-darwin/release/libtockslip_core.a" \
            -output "$SCRATCH_ROOT/cargo-target/libtockslip_core_universal.a"
        SWIFT_EXTRA_FLAGS+=(
            -Xswiftc -DTOCKSLIP_RUST_FFI
            -Xlinker "$SCRATCH_ROOT/cargo-target/libtockslip_core_universal.a"
        )
        RUST_FFI_LINKED=1
    else
        ARCH_FLAGS=()
        CARGO_TARGET_DIR="$SCRATCH_ROOT/cargo-target" \
            cargo build --manifest-path "$STAGE_SRC/core/Cargo.toml" --release --locked
        SWIFT_EXTRA_FLAGS+=(
            -Xswiftc -DTOCKSLIP_RUST_FFI
            -Xlinker "$SCRATCH_ROOT/cargo-target/release/libtockslip_core.a"
        )
        RUST_FFI_LINKED=1
    fi
else
    if [[ "${TOCKSLIP_REQUIRE_RUST_FFI:-0}" == "1" ]]; then
        echo "ERROR: TOCKSLIP_REQUIRE_RUST_FFI=1 is set but 'cargo' is not installed on PATH." >&2
        exit 1
    fi
    echo "==> Note: 'cargo' not found on PATH; compiling with Swift-parity core engine (set TOCKSLIP_REQUIRE_RUST_FFI=1 to require Rust FFI linkage)."
fi

echo "==> Generating zero-metadata AppIcon.icns..."
ICON_OUT="$SCRATCH_ROOT/AppIcon.icns"
/usr/bin/python3 "$REPO_ROOT/scripts/generate_app_icon.py" "$ICON_OUT"

echo "==> Compiling Native Swift 6 / AppKit executable (Tockslip, rust_ffi=$RUST_FFI_LINKED)..."
/usr/bin/swift build \
    --disable-sandbox \
    --package-path "$STAGE_SRC" \
    --scratch-path "$SCRATCH_ROOT/swift-scratch" \
    -c release \
    "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}" \
    "${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"}"

if [[ -f "$SCRATCH_ROOT/swift-scratch/apple/Products/Release/Tockslip" ]]; then
    BIN_PATH="$SCRATCH_ROOT/swift-scratch/apple/Products/Release/Tockslip"
else
    BIN_PATH="$SCRATCH_ROOT/swift-scratch/release/Tockslip"
fi

echo "==> Assembling macOS Application Bundle at: $APP_OUT_DIR"
rm -rf "$APP_OUT_DIR"
mkdir -p "$APP_OUT_DIR/Contents/MacOS" "$APP_OUT_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_OUT_DIR/Contents/MacOS/Tockslip"
/usr/bin/strip -u -r "$APP_OUT_DIR/Contents/MacOS/Tockslip"

echo "==> Stripping non-system host Xcode LC_RPATH entries..."
NON_SYSTEM_RPATHS=("${(@f)$(/usr/bin/otool -l "$APP_OUT_DIR/Contents/MacOS/Tockslip" | /usr/bin/awk '/cmd LC_RPATH/{f=1} f && /path /{print $2; f=0}' | /usr/bin/sort -u)}")
for rpath in "${NON_SYSTEM_RPATHS[@]}"; do
    [[ -z "$rpath" ]] && continue
    case "$rpath" in
        /usr/lib/swift|@loader_path*)
            ;;
        *)
            echo "    Removing non-system LC_RPATH: $rpath"
            /usr/bin/install_name_tool -delete_rpath "$rpath" "$APP_OUT_DIR/Contents/MacOS/Tockslip"
            ;;
    esac
done

chmod +x "$APP_OUT_DIR/Contents/MacOS/Tockslip"
cp "$STAGE_SRC/macos/Info.plist" "$APP_OUT_DIR/Contents/Info.plist"
cp "$STAGE_SRC/macos/PrivacyInfo.xcprivacy" "$APP_OUT_DIR/Contents/Resources/PrivacyInfo.xcprivacy"
cp "$ICON_OUT" "$APP_OUT_DIR/Contents/Resources/AppIcon.icns"

# Optional release stamping: TOCKSLIP_VERSION=1.2.3 overrides the marketing version and
# TOCKSLIP_BUILD_NUMBER the build number in the bundled Info.plist (before signing, so the
# signature covers the stamped values). Without them the checked-in Info.plist values ship.
if [[ -n "${TOCKSLIP_VERSION:-}" ]]; then
    if [[ ! "$TOCKSLIP_VERSION" =~ '^[0-9]+(\.[0-9]+){0,2}$' ]]; then
        echo "ERROR: TOCKSLIP_VERSION must be up to three dot-separated integers (got '$TOCKSLIP_VERSION')." >&2
        exit 1
    fi
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $TOCKSLIP_VERSION" "$APP_OUT_DIR/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${TOCKSLIP_BUILD_NUMBER:-$TOCKSLIP_VERSION}" "$APP_OUT_DIR/Contents/Info.plist"
fi

SIGN_IDENTITY="${TOCKSLIP_CODESIGN_IDENTITY:--}"
echo "==> Signing bundle with Hardened Runtime (--options runtime) and zero-network App.entitlements..."
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    /usr/bin/codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" --entitlements "$STAGE_SRC/macos/App.entitlements" "$APP_OUT_DIR"
else
    /usr/bin/codesign --force --deep --options runtime --sign - --entitlements "$STAGE_SRC/macos/App.entitlements" "$APP_OUT_DIR"
fi
/usr/bin/codesign --verify --deep --strict "$APP_OUT_DIR"
/usr/bin/lipo -info "$APP_OUT_DIR/Contents/MacOS/Tockslip"

SUM_DIR="$(dirname "$APP_OUT_DIR")"
(cd "$SUM_DIR" && /usr/bin/shasum -a 256 "Tockslip.app/Contents/MacOS/Tockslip" "Tockslip.app/Contents/Resources/AppIcon.icns" > "SHA256SUMS.txt")

echo "==> Signed zero-network Hardened Runtime bundle & checksums ready: $APP_OUT_DIR"
