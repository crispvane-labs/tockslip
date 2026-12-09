# Security Policy — Tockslip

## Supported Versions
Security updates are provided for the latest published release on `https://github.com/crispvane-labs/tockslip`.

## Architectural Security Invariants
Tockslip enforces defense-in-depth minimalism by design:
1. **Kernel Air-Gap & Hardened Runtime:** Zero macOS App Sandbox network entitlements (`com.apple.security.network.client` and `com.apple.security.network.server` omitted), macOS Hardened Runtime (`--options runtime`) enabled, and non-system host Xcode `LC_RPATH` entries stripped from the Mach-O binary.
2. **Inert Plain-Text Sanctuary:** Zero WebView/HTML/JavaScript engine, zero clickable links (`isAutomaticLinkDetectionEnabled = false`, `isAutomaticDataDetectionEnabled = false`), context-menu `"Open URL"` items stripped, and `Cmd + V` forced to pure UTF-8 `pasteAsPlainText`.
3. **7-OS Filename Sanitization & Bounded Parser:** Strips Unicode bidirectional override spoofing characters (`U+202A–U+202E` including `RLO`), control characters, path-traversal sequences, and reserved device names across macOS, Windows, Linux, ChromeOS, AluminiumOS, iOS, and Android (`<= 98` UTF-8 bytes including conflict forks, Unicode NFC). The boolean search parser fail-closes queries exceeding `2,048` UTF-8 bytes or `32` parenthesis nesting levels.
4. **Zero Third-Party Crate Supply-Chain Surface:** `tockslip-core` is implemented in 100% safe, zero-external-dependency Rust `std` (enforced in official CI via `TOCKSLIP_REQUIRE_RUST_FFI=1`).

## Reporting a Vulnerability (Coordinated Disclosure)
Please **do not** report security vulnerabilities in public GitHub issues.

1. Submit a report via **GitHub Private Vulnerability Reporting** (`Security` -> `Advisories` -> `Report a vulnerability`) in `https://github.com/crispvane-labs/tockslip`.
2. Include the affected version, macOS build details, minimal reproduction steps, and impact assessment.

## Response & EU Cyber Resilience Act (CRA Article 14) Timelines
- **Acknowledgement:** Within **24 hours** for actively exploited or critical vulnerabilities (aligned with EU CRA Article 14 early-warning obligations) and within **72 hours** for all other reports.
- **Remediation:** Verified vulnerabilities are patched on a priority branch, regression-tested across Rust and Swift test suites, audited for zero PII, and released with an updated CycloneDX SBOM (`sbom.cdx.json`).
