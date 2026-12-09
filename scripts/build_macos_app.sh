#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# Reproducible offline macOS .app bundle builder with zero-metadata AppIcon.icns,
# ad-hoc zero-network App Sandbox code signing, and SHA-256 release checksums.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH_ROOT="${TOCKSLIP_BUILD_SCRATCH:-/tmp/tockslip-build}"
APP_OUT_DIR="${1:-$REPO_ROOT/dist/Tockslip.app}"

mkdir -p "$SCRATCH_ROOT/clang-cache" "$SCRATCH_ROOT/module-cache"
export CLANG_MODULE_CACHE_PATH="$SCRATCH_ROOT/clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$SCRATCH_ROOT/module-cache"

SWIFT_EXTRA_FLAGS=(
    -Xswiftc -module-cache-path
    -Xswiftc "$SCRATCH_ROOT/module-cache"
)

echo "==> Staging clean-path zero-PII source snapshot..."
STAGE_SRC="$SCRATCH_ROOT/tockslip"
rm -rf "$STAGE_SRC"
mkdir -p "$STAGE_SRC"
cp -R "$REPO_ROOT/Package.swift" "$REPO_ROOT/Sources" "$REPO_ROOT/Tests" "$REPO_ROOT/core" "$REPO_ROOT/macos" "$STAGE_SRC/"

if command -v cargo >/dev/null 2>&1; then
    echo "==> Building portable Rust core staticlib (tockslip-core)..."
    CARGO_TARGET_DIR="$SCRATCH_ROOT/cargo-target" \
        cargo build --manifest-path "$STAGE_SRC/core/Cargo.toml" --release --offline
    SWIFT_EXTRA_FLAGS+=(
        -Xswiftc -DTOCKSLIP_RUST_FFI
        -Xlinker "$SCRATCH_ROOT/cargo-target/release/libtockslip_core.a"
    )
fi

echo "==> Generating zero-metadata AppIcon.icns..."
ICON_OUT="$SCRATCH_ROOT/AppIcon.icns"
/usr/bin/python3 "$REPO_ROOT/scripts/generate_app_icon.py" "$ICON_OUT"

echo "==> Compiling Native Swift 6 / AppKit executable (Tockslip)..."
/usr/bin/swift build \
    --disable-sandbox \
    --package-path "$STAGE_SRC" \
    --scratch-path "$SCRATCH_ROOT/swift-scratch" \
    -c release \
    "${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"}"

BIN_PATH="$SCRATCH_ROOT/swift-scratch/release/Tockslip"

echo "==> Assembling macOS Application Bundle at: $APP_OUT_DIR"
rm -rf "$APP_OUT_DIR"
mkdir -p "$APP_OUT_DIR/Contents/MacOS" "$APP_OUT_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_OUT_DIR/Contents/MacOS/Tockslip"
/usr/bin/strip -u -r "$APP_OUT_DIR/Contents/MacOS/Tockslip"
chmod +x "$APP_OUT_DIR/Contents/MacOS/Tockslip"
cp "$STAGE_SRC/macos/Info.plist" "$APP_OUT_DIR/Contents/Info.plist"
cp "$STAGE_SRC/macos/PrivacyInfo.xcprivacy" "$APP_OUT_DIR/Contents/Resources/PrivacyInfo.xcprivacy"
cp "$ICON_OUT" "$APP_OUT_DIR/Contents/Resources/AppIcon.icns"

echo "==> Signing bundle ad-hoc with zero-network App.entitlements..."
/usr/bin/codesign --force --sign - --entitlements "$STAGE_SRC/macos/App.entitlements" "$APP_OUT_DIR"
/usr/bin/codesign --verify --deep --strict "$APP_OUT_DIR"

SUM_DIR="$(dirname "$APP_OUT_DIR")"
(cd "$SUM_DIR" && /usr/bin/shasum -a 256 "Tockslip.app/Contents/MacOS/Tockslip" "Tockslip.app/Contents/Resources/AppIcon.icns" > "SHA256SUMS.txt")

echo "==> Signed zero-network bundle & checksums ready: $APP_OUT_DIR"
