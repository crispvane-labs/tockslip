# Tockslip macOS v0.5.5 — Release Notes

**Release Date:** 2026-12-20
**Platform:** macOS 14+ (Universal `arm64` + `x86_64`, Hardened Runtime, Zero-Network App Sandbox)
**Bundle Version:** `0.5.5` (Build `11`)

## New Features
- **Sidebar Layout & Persistent State:** Search box at the top, **Create New Note** directly below, followed by **Folders**, **Pinned**, **Tags**, and multi-select notes list. Sidebar collapsed/open state persists across app quits, macOS restarts, and shutdowns.
- **Pinned Notes & Multi-Select Move:** Multi-select notes in the sidebar, pin/unpin in batches, filter by **Pinned** (`✓ Pinned`), and right-click **Move…** / **Move N Notes…** to move Markdown notes to any folder via the native macOS Finder folder picker (`NSOpenPanel`) with collision-safe `_1`/`_2` renaming and partial-failure recovery.
- **Read-Only Tags Window & Export:** Click **Tags** (`✓ Tags`) to inspect all `#hashtags` alphabetically across your vault, and click **Save** to export the list as a UTF-8 `.md` note via `NSSavePanel`.
- **Live Word & Character Count Status Bar:** Dynamic live-updating counter anchored in the bottom-left corner below the sidebar, toggleable on/off in **`Settings → Word & Character Count Status Bar`**.
- **Programmer-Style Line Numbers:** Baseline-aligned vertical line-number gutter (`NSRulerView`) supporting soft-wrapped lines, Unicode line terminators, font zoom, and Light/Dark monochrome contrast, toggleable in **`Settings → Line Numbers`**.
- **Integrated Find & Replace:** **`Edit → Find in Current Slip…`** opens a 2-row pure-monochrome Find & Replace bar with live match counts, wrap-around **Prev** / **Next**, **Match Case (`Aa`)**, single **Replace**, single-pass **Replace All**, and full Undo (`⌘Z`).
- **Non-Destructive Hide/Show Markdown Syntax:** Toggle **`Settings → Hide Markdown Syntax`** to visually hide Markdown delimiters while keeping the underlying `.md` file 100% byte-for-byte intact and preserving `#hashtags`, `snake_case`, arithmetic, inline code, and fenced code blocks.
- **Launch At Login:** Native App Sandbox–compliant `SMAppService.mainApp` toggle under **`Settings → Launch At Login`** (zero extra entitlements or helper bundles).
- **Multi-Window Pop-Out Notes & Alphabetical Menus:** Open notes in independent editable pop-out windows (`Window → Open Note in New Window`), with all menu bar headers and nested dropdown menus sorted alphabetically.

## 4-Way Adversarial Audit Hardening (Antigravity + Claude Code + GitHub Copilot + Grok Build)
- Enforced strict vault-boundary & non-symlink validation, collision retry, and partial-failure bookkeeping in `VaultFolderController.moveNotesReportingFailures`.
- Hardened dirty auto-slug renames against unlisted disk collisions and case-only APFS collisions; guarded conflict-fork exhaustion (`fileWriteFileExists`) and coordinated dirty-save SHA-256 hashing.
- Added Mac App Store required-reason API declarations (`C617.1`, `3B52.1`, `CA92.1`) to `macos/PrivacyInfo.xcprivacy`.
- Hardened `VaultTagsIndex.saveTagsMarkdown` against unconfirmed derived-path overwrites, added security-scoped access on panel URLs, and added pop-out save-failure (`NOT SAVED`) and Hide Markdown Syntax parity.
- Added `NSLock` synchronization to `PinnedNotesStore`, cancel-and-resume disposal for never-activated `VaultDirectoryWatcher` sources, and read-only paste guards on `InertPlainTextView`.
- Hardened `.githooks/pre-commit --all` (works outside Git checkouts), `scripts/smoke_test_bundle.sh` (strict 3-key entitlements allowlist + full-bundle PII scan + version verification), `scripts/package_dmg.sh` (strict `hdiutil` error propagation), and `scripts/build_macos_app.sh` (scratch symlink/ownership guard + version stamping).
