#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# Reproducible offline macOS .app bundle builder.
# Uses /tmp/tockslip-build for ephemeral compiler caches so cloud-mounted
# project workspaces remain lightweight and 100% free of absolute build paths.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH_ROOT="${TOCKSLIP_BUILD_SCRATCH:-/tmp/tockslip-build}"
APP_OUT_DIR="${1:-$SCRATCH_ROOT/Tockslip.app}"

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

echo "==> Bundle assembled cleanly: $APP_OUT_DIR"
