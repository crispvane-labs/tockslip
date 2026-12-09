# Tockslip `v0.1.0` — Draft Public Release Notes & Pre-Launch Checklist

> **Release Status:** Draft prepared while `https://github.com/crispvane-labs/tockslip` remains **PRIVATE**. Do not publish until final human UAT sign-off and visibility decision are completed.

---

## Highlights (`v0.1.0`)

- **Instant Empty Body-Caret Capture (`Cmd + N` in `< 8 ms`):** Opens every new slip with a 100% blank Line 1 (`0` pre-filled `# ` characters) and the text cursor immediately blinking at Line 1, Column 0. Writes zero ghost files before your first non-empty keystroke or paste.
- **Stateless 7-OS Safe Filenames (`YYYY_DD_MMM_HH_mm_ss_A_<N>_<slug>.md`):** Computes ascending `<N>` statelessly (`max(N) + 1`) with zero hidden counter files. Bounded to `<= 98` UTF-8 bytes (including conflict forks) on valid Unicode grapheme boundaries across macOS, Windows, Linux, ChromeOS, AluminiumOS, iOS, and Android.
- **Kernel Air-Gapped Inert Plain-Text Editor:** Native `SF Mono` (`1.6x` line height, `PingFang` CJK fallback) rendering strictly Plain Text + ATX Markdown Headers (`# `–`###### `). Zero clickable links, zero DataDetectors, plain-text `Cmd + V` air-lock, Hardened Runtime (`--options runtime`), stripped host Xcode `LC_RPATH`, and zero App Sandbox network entitlements.
- **Google Core Boolean Master Search (`Cmd + Shift + F`) & Offline `Help` Menus:** Zero-PII in-memory boolean search (`AND`, `OR`, `-`, `"..."`, `(...)`, `prefix*`, `has:tag`, `-has:tag`, `is:untagged`, `tag:`, `intitle:`, `filename:`, `after:`, `before:`), bounded against oversized (`> 2,048` bytes) or deeply nested (`> 32` levels) queries, plus offline **Help → Search Operators & Commands Reference** and **Help → Features & Usage Guide**.
- **Cloud-Sync Resilience & Local Recovery:** Recursive visible subfolder + active-file watcher (`256`-folder cap), SHA-256 pre-write collision guard (clean external adoption, zero deletion resurrection, single `<= 98`-byte conflict fork rebound to active session, non-UTF-8 legacy protection), loud `NOT SAVED` error banner with local emergency recovery, 5-minute rolling snapshots (`Cmd + Shift + R`), and safe macOS System Trash deletion (`Cmd + Backspace`).
- **Universal macOS Binary + Zero-Dependency Rust Core:** Native Swift 6 / AppKit (`arm64` Apple Silicon + `x86_64` Intel) linked against zero-external-crate `tockslip-core`.

---

## End-User Verification Commands

```sh
# 1. Verify SHA-256 checksums
/usr/bin/shasum -a 256 -c SHA256SUMS.txt --ignore-missing

# 2. Verify GitHub SLSA Build Provenance
gh attestation verify Tockslip-0.1.0-macOS.zip --repo crispvane-labs/tockslip

# 3. Verify Hardened Runtime, Universal architectures, and zero-network sandbox
/usr/bin/codesign --verify --deep --strict Tockslip.app
/usr/bin/codesign -dvv Tockslip.app 2>&1 | /usr/bin/grep runtime
/usr/bin/codesign -d --entitlements :- Tockslip.app
/usr/bin/lipo -info Tockslip.app/Contents/MacOS/Tockslip
```

### Gatekeeper Note
- **Ad-Hoc FOSS Builds:** Signed with Hardened Runtime (`--options runtime --sign -`); on first launch after downloading from the internet, right-click `Tockslip.app` → **Open** → **Open**.
- **Optional Notarized Builds:** Maintainers with an off-repo Apple Developer ID can run `scripts/notarize_release.sh 0.1.0` using local Keychain credentials (zero secrets stored in Git).

---

## Pre-Launch Sign-Off Checklist (Before Making Repository Public)

- [ ] Manual macOS UAT (`UAT-01` through `UAT-10`) completed on `/Applications/Tockslip.app`
- [ ] `cargo test --manifest-path core/Cargo.toml --locked` passing (`8/8`)
- [ ] `swift test -c release` passing (`27/27`, `0` warnings)
- [ ] `./scripts/smoke_test_bundle.sh dist/Tockslip.app` passing (`7/7`)
- [ ] `.githooks/pre-commit --all` passing (`0` PII / secret hits)
- [ ] GitHub Actions `macos-15` CI green with `TOCKSLIP_REQUIRE_RUST_FFI=1` and SLSA provenance attested
- [ ] Explicit human decision on ad-hoc FOSS vs. off-repo Apple Developer ID notarized DMG
- [ ] Explicit human decision + Touch ID authorisation before flipping repository visibility to `PUBLIC`
