#!/usr/bin/env bash
# Build 16 KB page-size aligned libtockslip_jni.so for Android (arm64-v8a + x86_64)
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANDROID_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${ANDROID_DIR}/.." && pwd)"

ANDROID_SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
if [[ -n "${ANDROID_NDK_HOME:-}" ]]; then
  NDK_DIR="${ANDROID_NDK_HOME}"
else
  NDK_DIR="$(ls -d "${ANDROID_SDK}"/ndk/* 2>/dev/null | sort -V | tail -n 1 || true)"
fi

if [[ -z "${NDK_DIR}" || ! -d "${NDK_DIR}" ]]; then
  echo "ERROR: Android NDK not found. Set ANDROID_NDK_HOME or install NDK r28+ in Android SDK." >&2
  exit 1
fi

HOST_TAG=""
for candidate in darwin-arm64 darwin-x86_64 linux-x86_64; do
  if [[ -d "${NDK_DIR}/toolchains/llvm/prebuilt/${candidate}/bin" ]]; then
    HOST_TAG="${candidate}"
    break
  fi
done

if [[ -z "${HOST_TAG}" ]]; then
  echo "ERROR: Could not locate NDK LLVM prebuilt toolchain inside ${NDK_DIR}." >&2
  exit 1
fi

TOOLCHAIN_BIN="${NDK_DIR}/toolchains/llvm/prebuilt/${HOST_TAG}/bin"
LLVM_READELF="${TOOLCHAIN_BIN}/llvm-readelf"
LLVM_STRIP="${TOOLCHAIN_BIN}/llvm-strip"
JNI_SRC="${ANDROID_DIR}/app/src/main/cpp/tockslip_jni.c"
CORE_INCLUDE="${REPO_ROOT}/core/include"
CORE_MANIFEST="${REPO_ROOT}/core/Cargo.toml"

build_abi() {
  local rust_target="$1"
  local android_abi="$2"
  local clang_bin="$3"

  echo "==> Building tockslip-core (${rust_target}) -> ${android_abi} (16 KB ELF aligned)"
  cargo build --manifest-path "${CORE_MANIFEST}" --release --locked --target "${rust_target}"

  local target_root="${CARGO_TARGET_DIR:-${REPO_ROOT}/core/target}"
  local static_lib="${target_root}/${rust_target}/release/libtockslip_core.a"
  local out_dir="${ANDROID_DIR}/app/src/main/jniLibs/${android_abi}"
  local out_so="${out_dir}/libtockslip_jni.so"
  mkdir -p "${out_dir}"

  "${clang_bin}" \
    -shared \
    -fPIC \
    -O2 \
    -Wall -Wextra -Werror \
    -I"${CORE_INCLUDE}" \
    -Wl,-z,max-page-size=16384 \
    -Wl,-z,common-page-size=16384 \
    -Wl,--gc-sections \
    -Wl,-soname,libtockslip_jni.so \
    "${JNI_SRC}" \
    "${static_lib}" \
    -o "${out_so}"

  "${LLVM_STRIP}" --strip-unneeded "${out_so}"

  echo "==> Verifying 16 KB ELF LOAD alignment for ${android_abi}"
  local load_lines
  load_lines="$("${LLVM_READELF}" -l "${out_so}" | grep 'LOAD')"
  echo "${load_lines}"

  if echo "${load_lines}" | awk '{print $NF}' | grep -qvE '^0x(4000|8000|10000)$'; then
    echo "ERROR: ${out_so} failed 16 KB ELF LOAD alignment check!" >&2
    exit 1
  fi
  echo "OK: ${out_so} passed 16 KB ELF LOAD alignment ($(wc -c < "${out_so}" | tr -d ' ') bytes)"
}

build_abi "aarch64-linux-android" "arm64-v8a" "${TOOLCHAIN_BIN}/aarch64-linux-android29-clang"
build_abi "x86_64-linux-android" "x86_64" "${TOOLCHAIN_BIN}/x86_64-linux-android29-clang"

echo "ALL Android 16 KB JNI libraries built and verified successfully."
