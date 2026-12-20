# Tockslip

**Tockslip** is a 100% free and open-source (`Apache-2.0`), air-gapped, `<8 ms` body-caret plain-Markdown Zettelkasten slip-box and scratchpad for macOS—powered by **Native Swift 6 / AppKit (`NSTextView` TextKit 2)** and a **zero-dependency Portable Clean-Room Rust Core (`tockslip-core`)**.

> **Scope & Category Positioning:** Tockslip is purpose-built as an air-gapped Zettelkasten slip-box and plain-text scratchpad—not a web browser, rich-media scrapbook, or ePub/PDF/CMS typesetter. Because every note is saved as a pure, unpolluted UTF-8 CommonMark `.md` file in any folder you choose (`Documents`, `iCloud Drive`, `Google Drive`, `OneDrive`, or `Dropbox`), your folder coexists cleanly alongside external publishing and typesetting tools such as *Pandoc* or *Ulysses* External Folders.

---

## Core Architectural Guarantees

1. **Instant Empty Body-Caret Capture (`Cmd + N` in `~5–8 ms`):**
   - Opens every new slip with a **100% empty blank Line 1 (`0` pre-filled `# ` characters)** and the text cursor immediately blinking at Line 1, Column 0—so clipboard pastes (`Cmd + V`) land as literal `SF Mono` plain text without corrupting titles.
   - **Zero Ghost Files:** Disk writes occur lazily upon the first non-empty keystroke or paste. Closing an untouched blank slip writes `0` bytes and consumes no sequence index.
2. **Stateless 7-OS Safe Filenames (`YYYY_DD_MMM_HH_mm_ss_A_<N>_<slug>.md`):**
   - Automatically generates chronological + stateless ascending filenames (e.g., `2026_09_Dec_05_51_22_PM_1_koha-z39-50-checklist.md`, `2026_09_Dec_05_53_10_PM_2_idea.md`) derived directly from existing folder filenames (`max(N) + 1`) with **zero hidden counter files** to collide on cloud drives.
   - **One-Time Session Auto-Slug:** Derives a `lowercase-hyphenated` Unicode NFC slug (`<= 64` UTF-8 bytes on valid extended grapheme boundaries, preserving English and Mandarin/CJK characters intact; total filename `<= 98` UTF-8 bytes) after a `1.5 s` typing pause without blurring cursor focus, then **freezes the filename** on session close (`Cmd + R` manual rename available).
   - Validated across **macOS, Windows, Linux, ChromeOS, AluminiumOS, iOS, and Android** (stripping Bidi spoofing characters such as `U+202E`, control codes, forbidden symbols, trailing dots/spaces, and Windows `CON..LPT9` device names).
3. **Kernel Air-Gapped Inert Text Sanctuary & Monochrome macOS UI (`v0.5.5`):**
   - **High-Contrast Monochrome Design:** Pure `#000000` / `#FFFFFF` Light & Dark Aqua surfaces, four-rounded-corner monochrome buttons with non-duplicating `✓ ` active/clicked tick feedback, and strictly alphabetical menu bar & nested dropdown menus.
   - **Strictly Plain-Text Editor with Optional Visual Controls:** Native macOS `SF Mono` (`1.6x` line height, `PingFang` CJK cascade) Plain Text + ATX Markdown Headers (`# `–`###### `), optional **Hide/Show Markdown Syntax** (`Settings → Hide Markdown Syntax`, 100% non-destructive, preserving `#hashtags`, `snake_case`, inline code, and fenced code blocks), optional baseline-aligned programmer-style **Line Numbers** (`Settings → Line Numbers`), optional live bottom-left **Word & Character Count** status bar (`Settings → Word & Character Count Status Bar`), and integrated monochrome **Find & Replace** (`Edit → Find in Current Slip…`, full `⌘Z` Undo).
   - **Zero Clickable Links & Copy-Paste Air-Lock:** Auto-linkification, DataDetectors, smart quotes/dashes, and inline popups are **disabled**. `Cmd + V` forces pure UTF-8 `pasteAsPlainText`, right-click `"Open URL"` items are stripped, and macOS `App.entitlements` omits all network permissions (`com.apple.security.network.client` denied by kernel).
4. **Sidebar Workflow, Pinned Notes, Tags Index & Multi-Window Support (`v0.5.5`):**
   - Top-down sidebar layout: **Master Search Box** → **Create New Note** → **Folders** (opens notes folder in Finder) → **Pinned** (`✓ Pinned` filter + multi-select right-click **Pin** / **Unpin** / **Move…** to any folder via Finder folder picker) → **Tags** (`✓ Tags` alphabetical `#hashtag` read-only index with **Save** to `.md` via `NSSavePanel`) → multi-select notes list → live **Word & Character Count** status bar.
   - Persistent collapsed/open sidebar state across app quits and macOS restarts (`UserDefaults`), **Window → Open Note in New Window** (independent editable pop-out windows with live sync and Hide Markdown Syntax parity), **Launch At Login** (`SMAppService.mainApp` in `Settings → Launch At Login`), and customizable **Shortcut Keys** (`Help → Shortcut Keys` guide + `Settings → Shortcut Keys…`, zero default shortcuts on vanilla first launch).
5. **Cloud-Sync Resilience & Local Recovery Without Subscription Fees:**
   - Non-destructive recursive `.md` indexing across visible subfolders (skipping hidden `.*` dot-folders such as `.obsidian/`, `.git/`, and `.trash/`, skipping symlinks without hiding sibling notes, and never renaming pre-existing legacy `.md` files).
   - Live recursive folder + open-file watcher (capped at `256` visible directories to bound file descriptors), SHA-256 pre-write disk verification (clean sessions adopt external changes without rewriting disk and never resurrect externally deleted files; dirty collisions fork a single `<= 98`-byte `..._conflict_<HH_mm_ss>.md` copy and rebind the session; legacy non-UTF-8 files are never overwritten in place), loud `NOT SAVED` error banner with local emergency recovery backup, `FileManager.trashItem` safe deletion to macOS System Trash, and path-hashed 5-minute rolling plain-text snapshots in local `Application Support`.

---

## Master Search Box Operators (Recorded in macOS `Help` Menu)

Write operators with **no space after `:` or `-`**. Plain-text tags are written inside notes as standard CommonMark single-token words (`#koha`, `#book-notes`, `#book_notes`, `#library/koha`—no spaces inside tags).

| Category | Typed Command | Behavior | Example |
| :--- | :--- | :--- | :--- |
| **Core Boolean** | `term1 term2` / `term1 AND term2` | Matches notes containing all terms | `koha z3950` |
| **Core Boolean** | `term1 OR term2` *(or `\|`)* | Matches notes containing either term | `koha OR alma` |
| **Core Boolean** | `-term` / `-"phrase"` / `-(...)` | Excludes matching notes | `cataloguing -draft` |
| **Core Boolean** | `"exact phrase"` | Exact contiguous phrase match | `"marc 21 record"` |
| **Core Boolean** | `( ... )` | Parenthetical boolean precedence | `(koha OR folio) -archive` |
| **Wildcard** | `prefix*` | Prefix truncation match | `librar*` |
| **Tagged Notes** | `has:tag` | All notes with at least one tag | `has:tag after:2026-12-01` |
| **Untagged Notes** | `-has:tag` *(or `is:untagged`)* | All notes with zero tags | `-has:tag` |
| **Specific Tag** | `tag:<name>` *(or `#<name>`)* | Matches tag token (supports `tag:prefix*`) | `tag:library/*` |
| **Exclude Tag** | `-tag:<name>` *(or `-#<name>`)* | Excludes notes with tag token | `has:tag -tag:archive` |
| **Header / Title** | `intitle:<term>` *(or `inheader:`)* | Matches ATX headers or Line 1 / slug | `intitle:"weekly review"` |
| **Filename** | `filename:<term>` | Matches `.md` filename or subfolder | `filename:2026_09_Dec` |
| **Date Range** | `after:YYYY-MM-DD` / `before:YYYY-MM-DD` | Filters by slip timestamp or file date | `after:2026-01-01 before:2026-12-31` |

---

## Repository Layout

- `core/` — Portable zero-dependency Rust crate (`tockslip-core`) + C-ABI FFI header (`include/tockslip_core.h`).
- `Package.swift` & `Sources/` / `Tests/` — Native Swift 6 / AppKit (`NSTextView` TextKit 2) macOS application, C-ABI FFI bindings, and XCTest integration suite.
- `macos/` — Hardened zero-network `App.entitlements` (3 minimal keys), `Info.plist` (`v0.5.5`, build `11`), and App Store–ready `PrivacyInfo.xcprivacy` (`C617.1`, `3B52.1`, `CA92.1`).
- `scripts/build_macos_app.sh` — Reproducible offline Universal `.app` bundle assembler with non-system `LC_RPATH` stripping, Hardened Runtime (`--options runtime`) + zero-network App Sandbox signing, and optional `TOCKSLIP_REQUIRE_RUST_FFI=1` enforcement (enabled in GitHub Actions CI).
- `sbom.cdx.json` — CycloneDX 1.5 Software Bill of Materials.

## License & Brand Notice

Licensed under the **Apache License, Version 2.0** (`LICENSE`). Project name and branding are reserved per `TRADEMARK_NOTICE.md`. Coordinated vulnerability reporting follows `SECURITY.md` (EU CRA Article 14 aligned).

## Official Website & Legal Documentation

- **Official Website:** [https://www.crispvanelabs.com/](https://www.crispvanelabs.com/)
- **Privacy Policy:** [https://www.crispvanelabs.com/tockslip-privacy](https://www.crispvanelabs.com/tockslip-privacy)
