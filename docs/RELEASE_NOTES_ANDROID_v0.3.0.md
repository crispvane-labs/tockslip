# Tockslip for Android `v0.3.0` (`versionCode = 3`) — Release Notes

**Release Date:** 11 December 2026  
**Application ID:** `org.crispvane.tockslip`  
**Version:** `0.3.0` (`versionCode = 3`, `targetSdk = 36`, `minSdk = 29`)

---

## Bidirectional Live Sync & Cloud Provider Hardening (`macOS <-> Google Drive <-> Pixel`)

1. **Event-Driven Push Watchers + Sub-Second Foreground Live Sync (`SlipEditorSession`, `SafGateway`, `VaultRepository`):**
   - Registers live `ContentObserver`s across the SAF vault tree URI, child-documents URI, active slip document URI, and dynamic provider `cursor.notificationUri` handles, paired with recursive `FileObserver` monitoring for the local Private Vault (`40 ms` atomic-burst coalescing).
   - Runs a foreground-only sub-second delta-sync heartbeat while `RESUMED` (`350 ms` active-note stream/SHA-256 probe, `1,400 ms` directory & `ContentResolver.refresh()` sweep, accelerating automatically to `250 ms` whenever `DocumentsContract.EXTRA_LOADING` indicates an ongoing cloud sync) and halts automatically on `ON_STOP` for zero background battery drain.
   - Yields immediately whenever local keystroke debounce or an in-flight save mutex is active so 120 Hz typing and IME composition are never interrupted.
2. **Desktop Atomic-Save URI Replacement Reconciliation:**
   - Reconciles the currently open note by both `id` and `relativeFilename` while bypassing `(lastModified, size)` index cache for the active file, ensuring atomic temp-write + rename saves on macOS (which may mint a new SAF document URI on cloud providers even while the old URI still serves cached bytes) hot-reload immediately into the open Android editor without false external-delete drops.
3. **Lossless Bidirectional `A -> AB -> A` Round-Trip Sync:**
   - Scopes historical `knownOwnWriteHashes` stale-read suppression strictly to the 30-second local-write settle window and resets own-write hash history upon adopting an external edit, ensuring reverting a note on desktop back to an earlier text immediately propagates back to Android.
   - Advances the editor caret cleanly to the end of appended external text when the user's cursor was resting at the end of the note (clamping safely otherwise).
4. **Manual Instant Force-Sync Trigger (Preserving Clean UI Layout):**
   - Adds **Sync Vault Now** inside the top-right `⋮` overflow menu and supports tapping the `SAF Folder` / `Private Vault` status badge for immediate `ContentResolver.refresh()` + byte re-verification, while keeping all secondary actions under `⋮` and only the single centered `+` button above the keyboard.
5. **macOS Bidirectional Watcher Upgrade (`VaultDirectoryWatcher.swift`, `TockslipMain.swift`):**
   - Automatically rebinds the active-file `kqueue` descriptor across `.delete`/`.rename`/`.revoke` atomic inode replacements, adds a `350 ms` `(st_ino, st_size, st_mtimespec)` `FileProvider` signature heartbeat, and tightens watcher debounce to `50 ms`.
