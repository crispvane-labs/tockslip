#!/usr/bin/env bash
# Build a host (macOS/Linux) libtockslip_jni so JVM unit tests run against the real Rust core.
# Output: android/.host-jni/ (git-ignored, never packaged into APK/AAB).
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANDROID_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${ANDROID_DIR}/.." && pwd)"

if [[ -z "${JAVA_HOME:-}" ]]; then
  if [[ -d "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home" ]]; then
    JAVA_HOME="/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"
  elif command -v /usr/libexec/java_home >/dev/null 2>&1; then
    JAVA_HOME="$(/usr/libexec/java_home 2>/dev/null || true)"
  fi
fi

if [[ -z "${JAVA_HOME:-}" || ! -f "${JAVA_HOME}/include/jni.h" ]]; then
  echo "ERROR: JAVA_HOME must point to a JDK containing include/jni.h." >&2
  exit 1
fi

case "$(uname -s)" in
  Darwin) JNI_OS_DIR="darwin"; LIB_NAME="libtockslip_jni.dylib" ;;
  Linux) JNI_OS_DIR="linux"; LIB_NAME="libtockslip_jni.so" ;;
  *) echo "ERROR: Unsupported host OS for JVM host JNI build." >&2; exit 1 ;;
esac

cargo build --manifest-path "${REPO_ROOT}/core/Cargo.toml" --release --locked
TARGET_ROOT="${CARGO_TARGET_DIR:-${REPO_ROOT}/core/target}"
OUT_DIR="${ANDROID_DIR}/.host-jni"
mkdir -p "${OUT_DIR}"

"${CC:-cc}" -shared -fPIC -O2 -Wall -Wextra -Werror \
  -I"${REPO_ROOT}/core/include" \
  -I"${JAVA_HOME}/include" \
  -I"${JAVA_HOME}/include/${JNI_OS_DIR}" \
  "${ANDROID_DIR}/app/src/main/cpp/tockslip_jni.c" \
  "${TARGET_ROOT}/release/libtockslip_core.a" \
  -o "${OUT_DIR}/${LIB_NAME}"

echo "OK: Built host JNI test library at android/.host-jni/${LIB_NAME}"
