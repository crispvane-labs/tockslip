# Tockslip for Android `v0.2.0` (`versionCode 2`) — Release Notes

**Release Date:** 11 December 2026  
**Application ID:** `org.crispvane.tockslip`  
**Target Flagship:** Google Pixel 11 Pro XL (Android 17 / `API 37`, `arm64-v8a`, 16 KB ELF aligned)  
**Provenance:** Canonical Antigravity `v0.2.0` synthesis following 3-way clean-room empirical QA triangulation (`v0` vs. Track A `claude` vs. Track B `grok-build`).

---

## What's New in `v0.2.0`

1. **Buffer-Bound `SlipEditorSession` & Lifecycle Persistence (`TockslipViewModel`):**
   - Every editing session is bound to an immutable buffer target (`EditTarget`), preventing late cloud saves from ever overwriting another note after pressing `+` or switching notes.
   - Outgoing text inside the debounce window is automatically flushed on `+`, slip switch, snapshot restore, vault switch, and app backgrounding (`ON_STOP`).
   - Survives screen rotation, font-scale/display-size changes, and multi-window transitions via `TockslipViewModel` (`SavedStateHandle` stores only the active slip ID, never note text).
2. **Hardened Google Drive & SAF Storage Engine (`SafGateway` + Non-Resurrection Sync):**
   - Single-query `DocumentsContract` directory traversal with `(lastModified, size)` caching, `4 MiB` oversized file protection, `content://` preference validation, automatic old-grant release, and crash-free fallback to `Private Vault` if a SAF folder grant is revoked.
   - Honors Tockslip's external-delete non-resurrection guarantee: clean buffers drop externally deleted files without recreating them, while dirty buffers relocate unsaved edits into a brand-new numbered slip (`RelocatedAfterExternalDelete`).
   - Bounded `64`-entry `knownOwnWriteHashes` + `30 s` SAF settle window + `60 s` failure-snapshot coalescing + mandatory pre-delete snapshot of the latest editor text.
3. **Refined Plain-Text No-Emoji Sanctuary & 120 Hz Editor Performance:**
   - Preserves Indic/Persian Zero-Width Joiners (`U+200D`) between letters while stripping ZWJ adjacent to visual emoji, adds default-emoji square and subdivision-flag tag ranges, preserves cursor position when visual emoji are stripped, enforces `readOnly = true` on legacy non-UTF-8 files, and maps UTF-8 header byte offsets to UTF-16 char indices in a single O(N) linear pass.
4. **Prefix-Preserving Rename, Dark-Launch Polish & Lean Release Packaging:**
   - Manual rename edits only the slug of schema-named slips (`YYYY_DD_MMM_HH_mm_ss_A_<N>_<slug>.md`), preserving chronological sorting and `after:`/`before:` date search.
   - Added `Theme.Tockslip` (`values` + `values-night`) to eliminate light launch flash in Dark Mode, added `verifyJniLibs` fail-fast Gradle verification, and excluded `DebugProbesKt.bin` and `kotlin-tooling-metadata.json` from release bundles.
