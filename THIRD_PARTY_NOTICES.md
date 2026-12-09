# Third-Party Notices — Tockslip

**Tockslip** (`org.crispvane.tockslip`) is engineered with a **zero-third-party-library** dependency posture across both its portable Rust core (`tockslip-core`) and its native macOS Swift 6 / AppKit shell (`TockslipMac`).

## 1. Bundled Third-Party Open-Source Libraries
- **None (`0` external crates, `0` Swift Package Manager third-party packages, `0` CocoaPods, `0` npm packages).**

## 2. Standard Language & Operating-System Platform Runtimes
Tockslip links solely against standard compiler and operating-system system frameworks provided by the target platform:
- **Rust Standard Library (`std` / `core` / `alloc`)** — Dual-licensed under `MIT OR Apache-2.0` by The Rust Project Developers.
- **Apple macOS System Frameworks (`Foundation`, `AppKit`, `CryptoKit`, `Darwin`)** — Provided dynamically by macOS under the Apple Xcode / macOS SDK license terms.
- **Typography (`SF Mono` / `PingFang`)** — Accessed dynamically via Apple's system font API (`NSFont.monospacedSystemFont`); zero font binaries are bundled or redistributed in this repository.
