# Third-Party Notices — Tockslip

## 1. Portable Rust Core (`tockslip-core`) & macOS Shell (`TockslipMac`)
Both `tockslip-core` and `TockslipMac` maintain a **zero-third-party-library** dependency posture (`0` external crates, `0` Swift Package Manager packages, `0` CocoaPods, `0` npm packages), linking solely against:
- **Rust Standard Library (`std` / `core` / `alloc`)** — Dual-licensed under `MIT OR Apache-2.0` by The Rust Project Developers.
- **Apple macOS System Frameworks (`Foundation`, `AppKit`, `CryptoKit`, `Darwin`)** — Provided dynamically by macOS under the Apple Xcode / macOS SDK license terms.
- **macOS Typography (`SF Mono` / `PingFang`)** — Accessed dynamically via Apple's system font API (`NSFont.monospacedSystemFont`); zero font binaries are bundled or redistributed.

## 2. Android Shell (`TockslipAndroid` `v0.2.0` — `android/`)
The native Android shell (`org.crispvane.tockslip`, `versionName = "0.2.0"`, `versionCode = 2`) links against `tockslip-core` via a zero-external-crate C JNI shim (`tockslip_jni.c`) and uses only official first-party AndroidX / Kotlin Jetpack libraries (zero analytics, ad, crash-telemetry, or network SDKs):
- **AndroidX & Jetpack Compose (`compose-bom`, `core-ktx`, `activity-compose`, `lifecycle-runtime-*`, `lifecycle-viewmodel-*`, `profileinstaller`, `material3`)** — Copyright The Android Open Source Project, licensed under `Apache-2.0`.
- **Kotlin Standard Library & Coroutines** — Copyright JetBrains s.r.o. and Kotlin Programming Language contributors, licensed under `Apache-2.0`.
- **Android Typography (`FontFamily.Monospace`)** — Accessed dynamically via Android system fonts; zero font binaries are bundled or redistributed.
