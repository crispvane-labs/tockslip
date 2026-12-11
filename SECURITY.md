# Security Policy — Tockslip

## Supported Versions
Security updates are provided for the latest published release on `https://github.com/crispvane-labs/tockslip` (macOS `v0.1.0+` and Android `v0.2.0+`).

## Architectural Security Invariants
Tockslip enforces defense-in-depth minimalism by design:
1. **Kernel Air-Gap & Hardened Runtime (macOS):** Zero macOS App Sandbox network entitlements (`com.apple.security.network.client` and `com.apple.security.network.server` omitted), macOS Hardened Runtime (`--options runtime`) enabled, and non-system host Xcode `LC_RPATH` entries stripped from the Mach-O binary.
2. **Inert Plain-Text Sanctuary:** Zero WebView/HTML/JavaScript engine, zero clickable links, zero visual emoji/emoticon conversion (`EmojiCompatInitializer` removed + `EmojiSupportMatch.None` + input/paste codepoint filter), context-menu `"Open URL"` items stripped, and paste forced to pure UTF-8 plain text.
3. **7-OS Filename Sanitization & Bounded Parser:** Strips Unicode bidirectional override spoofing characters (`U+202A–U+202E` including `RLO`), control characters, path-traversal sequences, and reserved device names across macOS, Windows, Linux, ChromeOS, AluminiumOS, iOS, and Android (`<= 98` UTF-8 bytes including conflict forks, Unicode NFC). The boolean search parser fail-closes queries exceeding `2,048` UTF-8 bytes or `32` parenthesis nesting levels.
4. **Zero Third-Party Crate Supply-Chain Surface:** `tockslip-core` is implemented in 100% safe, zero-external-dependency Rust `std` with `std::panic::catch_unwind` FFI guards (enforced in official CI via `TOCKSLIP_REQUIRE_RUST_FFI=1`).
5. **Android Air-Gap, Storage & Save Integrity (`v0.2.0`):** The source `AndroidManifest.xml` declares zero `<uses-permission>` entries, and the merged release manifest carries zero `INTERNET`, `ACCESS_NETWORK_STATE`, or `MANAGE_EXTERNAL_STORAGE` permissions (its sole merged entry is the self-granted, signature-level `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` contributed by `androidx.core`). External folders are accessed exclusively via the Storage Access Framework (`content://` tree URIs); revoked folder grants fall back safely to the private vault, and superseded URI grants are released. Saves are serialized, bound to an immutable buffer target (preventing cross-note overwrite on slow cloud providers), flushed on backgrounding (`ON_STOP`), never resurrect externally deleted files, and never overwrite legacy non-UTF-8 files. Only the active slip ID—never note text—is stored in `SavedStateHandle`. Files exceeding `4 MiB` are skipped during indexing to bound memory.

## Reporting a Vulnerability (Coordinated Disclosure)
Please **do not** report security vulnerabilities in public GitHub issues.

1. Submit a report via **GitHub Private Vulnerability Reporting** (`Security` -> `Advisories` -> `Report a vulnerability`) in `https://github.com/crispvane-labs/tockslip`.
2. Include the affected version, OS/device build details, minimal reproduction steps, and impact assessment.

## Response & EU Cyber Resilience Act (CRA Article 14) Timelines
- **Acknowledgement:** Within **24 hours** for actively exploited or critical vulnerabilities (aligned with EU CRA Article 14 early-warning obligations) and within **72 hours** for all other reports.
- **Remediation:** Verified vulnerabilities are patched on a priority branch, regression-tested across Rust, Swift, and Android JVM test suites, audited for zero PII, and released with an updated CycloneDX SBOM (`sbom.cdx.json`).
