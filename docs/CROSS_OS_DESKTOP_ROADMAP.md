# Tockslip — Phase 6 Cross-OS Desktop Architecture Roadmap

**Baseline:** `v0.1.0` macOS Universal (`arm64` + `x86_64`)  
**Shared Core:** Zero-Dependency Portable Rust Engine (`core/`, `tockslip-core`, C-ABI `core/include/tockslip_core.h`)

---

## 1. Guiding Principle: One Zero-Dependency Core, Native OS Shells

Tockslip's macOS release already isolates all domain logic inside `core/` (`tockslip-core`) with **zero external crates** and a stable C-ABI (`core/include/tockslip_core.h`):

- `tockslip_sanitize_slug` — 7-OS Unicode NFC, Bidi-strip (`U+202E`), and Windows reserved-device (`CON`–`LPT9`) sanitization.
- `tockslip_format_filename` — Stateless `YYYY_DD_MMM_HH_mm_ss_A_<N>_<slug>.md` formatting (`<= 98` UTF-8 bytes).
- `tockslip_next_sequence_index` — Stateless `max(N) + 1` sequence resolution.
- `tockslip_sha256_hex` — Pure Rust RFC 6234 SHA-256 for pre-write external-change detection.
- `tockslip_matches_query` — Bounded (`<= 2,048` UTF-8 bytes, `<= 32` nesting depth) Google Core Boolean + CommonMark plain-tag query engine.

Every future desktop platform binds directly to this exact C-ABI without duplicating filename, tag, or search semantics.

---

## 2. Target Desktop Platforms & Native Shell Stack

| Platform | Target UI Toolkit | FFI Binding Path | Native Sandbox / Air-Gap Mechanism | System Trash API |
| :--- | :--- | :--- | :--- | :--- |
| **macOS 14.0+** *(Shipped v0.1.0)* | Swift 6 / AppKit (`NSTextView`) | Direct C-ABI staticlib (`libtockslip_core_universal.a`) | macOS App Sandbox (`0` network entitlements) + Hardened Runtime | `FileManager.trashItem` |
| **Windows 11 (`x64` / `arm64`)** | WinUI 3 / Windows App SDK (C++20 or Rust `windows-rs`) | Static `.lib` (`x86_64-pc-windows-msvc`, `aarch64-pc-windows-msvc`) | MSIX AppContainer (`0` `internetClient` / `privateNetworkClientServer` capabilities) | `IFileOperation::DeleteItem` (`FOF_ALLOWUNDO`) |
| **Linux (`x86_64` / `aarch64`)** | GTK4 + `libadwaita` (`GtkTextView` inert buffer) | Static `.a` (`x86_64-unknown-linux-gnu`, `aarch64-unknown-linux-gnu`) | Flatpak sandbox (`--unshare=network`, portal-only folder picker) | `g_file_trash` (FreeDesktop.org Trash spec) |
| **ChromeOS / AluminiumOS** | Crostini / Linux GTK4 Flatpak or native Android/Desktop bridge | Same Linux `aarch64`/`x86_64` staticlib (or `16 KB`-aligned `.so` for Android container) | Container network isolation + user-selected folder mount | FreeDesktop.org Trash / OS Trash provider |

---

## 3. Non-Negotiable Cross-OS Parity Invariants

Every future desktop shell MUST pass the same behavioral parity gates established in macOS `v0.1.0`:

1. **`< 8 ms` Empty Line-1 Caret:** New note (`Ctrl + N` on Windows/Linux/ChromeOS) opens a 100% blank plain-text buffer with zero ghost files written before the first non-empty character.
2. **Strictly 2 Visual Primitives:** Monospace plain UTF-8 text + ATX headers (`# `–`###### `); zero clickable URLs, zero WebView/HTML engines, zero counters, plain-text `Ctrl + V` paste air-lock.
3. **Sync Safety Parity:** Clean sessions adopt external edits without overwriting or resurrecting deleted files; dirty collisions produce a single `<= 98`-byte `_conflict_HH_mm_ss.md` fork rebound to the active session; legacy non-UTF-8 files are never overwritten in place; missing vault roots fail loudly with a `NOT SAVED` banner and local emergency recovery copy.
4. **Zero-PII Build & Distribution Hygiene:** Reproducible CI builds, CycloneDX SBOM (`sbom.cdx.json`), SLSA Build Provenance attestations, and automated zero-PII binary string inspection.

---

## 4. Recommended Phased Execution Order

1. **Phase 6A — C-ABI Expansion:** Expose `tockslip_format_conflict_filename` and `tockslip_extract_atx_headers` in `core/include/tockslip_core.h` so non-Swift shells share 100% of conflict naming and header-range lexing.
2. **Phase 6B — Linux GTK4 / Flatpak Shell:** Fastest CI-verifiable second desktop target (`ubuntu-24.04` runner), validating Flatpak `--unshare=network` and FreeDesktop portal folder access.
3. **Phase 6C — Windows 11 MSIX Shell:** Native WinUI 3 / AppContainer build (`windows-2025` runner) validating zero-network capability manifest and Windows reserved-name edge cases.
4. **Phase 6D — ChromeOS & AluminiumOS Verification:** Package and verify Linux/desktop container distribution and `16 KB` native page-size alignment ahead of Phase 7 mobile (`iOS` / `Android`).
