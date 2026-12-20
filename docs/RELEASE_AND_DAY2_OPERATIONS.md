# Release Verification Kit, Store Metadata & Day-2 Operations Runbook

**Application:** Tockslip for macOS (`org.crispvane.tockslip`)  
**Publisher:** Tockslip Contributors  
**License:** Apache License 2.0 (`LICENSE`, with brand assets reserved under `TRADEMARK_NOTICE.md`)  
**Baseline Date:** 2026-12-09

---

## 1. End-User Cryptographic & Air-Gap Verification Guide

Every official `Tockslip-<version>-macOS.zip` release archive is built reproducibly on `macos-15` from zero-dependency Rust (`core/`, `tockslip-core`) and Native Swift 6 / AppKit (`Sources/`), accompanied by `SHA256SUMS.txt`, a CycloneDX 1.5 Software Bill of Materials (`sbom.cdx.json`), and a GitHub SLSA Build Provenance attestation.

### 1.1 Verify SHA-256 Digest
Run from the directory containing the downloaded release archive and `SHA256SUMS.txt`:

```sh
/usr/bin/shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

### 1.2 Verify GitHub SLSA Build Provenance Attestation
Using the GitHub CLI (`gh >= 2.50`):

```sh
gh attestation verify Tockslip-0.1.0-macOS.zip --repo crispvane-labs/tockslip
```

### 1.3 Verify Kernel Air-Gapped Zero-Network App Sandbox, Hardened Runtime & Clean `LC_RPATH`
After extracting `Tockslip.app`, confirm that `com.apple.security.app-sandbox` and Hardened Runtime (`runtime`) are enabled, that **neither** `com.apple.security.network.client` **nor** `com.apple.security.network.server` is present, and that no host Xcode `LC_RPATH` entries remain:

```sh
/usr/bin/codesign --verify --deep --strict Tockslip.app
/usr/bin/codesign -dvv Tockslip.app 2>&1 | grep runtime
/usr/bin/codesign -d --entitlements :- Tockslip.app
/usr/bin/lipo -info Tockslip.app/Contents/MacOS/Tockslip
/usr/bin/otool -l Tockslip.app/Contents/MacOS/Tockslip | awk '/cmd LC_RPATH/{f=1} f && /path /{print $2; f=0}'
```

To verify whether a build linked the Rust `tockslip-core` C-ABI static library (`TOCKSLIP_REQUIRE_RUST_FFI=1`, enforced automatically in GitHub Actions `macos-15` CI):

```sh
/usr/bin/nm -gU Tockslip.app/Contents/MacOS/Tockslip | grep tockslip_format_filename
```

Expected entitlement keys (`3` total, `0` network keys):
- `com.apple.security.app-sandbox = true`
- `com.apple.security.files.user-selected.read-write = true`
- `com.apple.security.files.bookmarks.app-scope = true`

---

## 2. macOS Distribution & Store Readiness Metadata (2026 Baseline)

| Compliance & Store Field | Verified Declaration for Tockslip v1.0 |
| :--- | :--- |
| **Bundle Identifier** | `org.crispvane.tockslip` |
| **Minimum Deployment Target** | macOS 14.0 Sonoma (`LSMinimumSystemVersion = 14.0`) |
| **Architectures** | Universal Mach-O (`arm64` Apple Silicon + `x86_64` Intel) |
| **Export Compliance (`ITSAppUsesNonExemptEncryption`)** | `false` (100% unencrypted UTF-8 CommonMark `.md` files; zero custom or non-exempt cryptography; SHA-256 used solely for local pre-write file-change collision detection) |
| **Apple Privacy Manifest (`PrivacyInfo.xcprivacy`)** | `NSPrivacyTracking = false`, `NSPrivacyTrackingDomains = []`, `NSPrivacyCollectedDataTypes = []`, Required-Reason File Timestamp API `NSPrivacyAccessedAPICategoryFileTimestamp` -> `C617.1` + `3B52.1`, Required-Reason UserDefaults API `NSPrivacyAccessedAPICategoryUserDefaults` -> `CA92.1` |
| **App Store Age Rating (2026 Global Matrix)** | `4+` (Zero user-generated social feed, zero unrestricted web browser/WebView, zero clickable links, zero in-app purchases, zero third-party SDKs) |
| **App Privacy Nutrition Label** | **Data Not Collected** (Zero data leaves the device; kernel-enforced zero network entitlements) |
| **Australian Privacy Act 1988 (10 Dec 2026 APP 1.7–1.9)** | Zero personal data collection and zero Automated Decision-Making (ADM) systems |
| **EU AI Act Article 50** | Not an AI system; zero embedded generative models or synthetic outputs |
| **WCAG 2.2 AA / European Accessibility Act (EAA)** | Full keyboard-only operation (`Cmd + N`, `Cmd + O`, `Cmd + Shift + F`, `Cmd + F`, `Cmd + R`, `Cmd + Shift + R`, `Cmd + =` / `Cmd + -` / `Cmd + 0`, `Esc` focus-trap exit) and AppKit VoiceOver accessibility labels |

### Optional Off-Repo Developer ID Notarization / Mac App Store Signing
The Git repository intentionally tracks **zero** signing certificates, Apple Team IDs, `.p12` files, or `.p8` App Store Connect keys. Default local/FOSS builds are signed ad-hoc (`--sign -`) with Hardened Runtime (`--options runtime`); macOS Gatekeeper may quarantine unsigned/ad-hoc downloads from the internet unless signed with an Apple Developer ID certificate and notarized via `xcrun notarytool`.

To produce a notarized, stapled, Gatekeeper-verified `.dmg` using isolated local macOS Keychain credentials (zero secrets in Git):

```sh
# One-time local Keychain profile setup (outside Git):
xcrun notarytool store-credentials "tockslip-notary" \
  --apple-id "<your-apple-id>" \
  --team-id "<your-team-id>" \
  --password "<app-specific-password>"

# Build Universal Rust-FFI bundle, sign with --timestamp, notarize, staple & verify:
TOCKSLIP_CODESIGN_IDENTITY="Developer ID Application: <Isolated Off-Repo Identity>" \
TOCKSLIP_NOTARY_PROFILE="tockslip-notary" \
  ./scripts/notarize_release.sh 0.1.0
```

---

## 3. Day-2 Operations & EU Cyber Resilience Act (CRA) Article 14 Runbook

### 3.1 Coordinated Vulnerability Intake & Response SLA
All vulnerability reports arrive privately through **GitHub Private Vulnerability Reporting** on `https://github.com/crispvane-labs/tockslip/security/advisories/new` (documented in `SECURITY.md`).

1. **Within 24 Hours (Triage & Early Warning Check):**
   - Acknowledge receipt privately inside the GitHub Security Advisory workspace.
   - Determine whether the vulnerability is **actively exploited**; if an actively exploited severe flaw is ever confirmed in a distributed release, prepare the mandatory `24`-hour early-warning advisory notification aligned with EU CRA Article 14 timelines.
2. **Within 72 Hours (Root-Cause Assessment & Containment):**
   - Reproduce the issue in an isolated XCTest or Rust `core/` unit test (`Tests/TockslipTests/` or `core/src/lib.rs`).
   - Confirm blast-radius boundaries (noting Tockslip's zero-network sandbox and zero external Rust/Swift package dependencies eliminate remote code-execution network vectors and third-party crate supply-chain CVEs).
3. **Patch Verification & Release Cadence:**
   - Implement the fix with a regression unit test.
   - Run the full pre-release gate before tagging:
     ```sh
     python3 .githooks/pre-commit --all
     cargo test --manifest-path core/Cargo.toml --locked
     swift test -c release
     ./scripts/build_macos_app.sh dist/Tockslip.app
     ./scripts/package_dmg.sh <new-version>
     ./scripts/smoke_test_bundle.sh dist/Tockslip.app
     ```
   - Update `sbom.cdx.json` version metadata, push the signed tag so GitHub Actions generates a fresh SLSA Build Provenance attestation, and publish the coordinated GitHub Security Advisory credit.

### 3.2 Pre-Update Policy Drift & Platform Baseline Check
At the start of every future release cycle (`v1.x` desktop expansion to Windows, Linux, ChromeOS, and AluminiumOS; `v2.0` mobile expansion to iOS and Android):
- Re-verify target OS SDK minimums, Apple `PrivacyInfo.xcprivacy` reason codes, Android `16 KB` native page-size alignment (when `tockslip-core` is cross-compiled to Android NDK `.so` in v2.0), store package size budgets, and current Australian/international statutory rules.
- Re-run `.githooks/pre-commit --all` and binary symbol inspection (`/usr/bin/strings`) to guarantee `100%` Zero-PII repository and binary hygiene across every release.
