# Tockslip — Stage 3 Independent Paid Audit Brief (BetaTesting.com, NDA)

> **Stage 3 Scope (Recommended Shoestring Plan):** Run after Stage 2 volunteer TestFlight bugs are resolved.  
> **Target Cohort:** 5 independent macOS testers (`macOS 14.0+`, mix of Apple Silicon and Intel) under a **private NDA**, installing via your **TestFlight for Mac** link (`~$100–$200` budget).

---

## 1. Tester Eligibility & Environment Requirements
- **OS:** macOS 14.0 Sonoma or newer (at least 3 Apple Silicon Macs and 1–2 Intel Macs if available).
- **Install Method:** Install **Tockslip** exclusively via the provided **TestFlight for Mac** invitation link so testers validate the exact Mac App Store sandboxed experience.
- **Deliverables per Tester:**
  1. One **recorded UX walkthrough video** (screen + voice narration, `10–15 minutes`) covering Tasks 1–6 below.
  2. One **structured bug & usability report** using the severity rubric in Section 3.

---

## 2. Recorded Walkthrough Test Tasks (60–90 Minutes Total)

1. **Task 1 — Cold Start & Instant Capture (`UAT-01`, `UAT-02`):**
   - Launch Tockslip fresh from Applications. Verify the cursor is immediately blinking on Line 1 in a blank note.
   - Press `Cmd + N` three times without typing; confirm zero empty `.md` files were created.
   - Type a title and 2 paragraphs, pause `2 s`, and verify automatic slug naming without losing cursor focus. Switch notes, return, and verify the filename stays frozen.
2. **Task 2 — Cloud Folder Switching & Manual Rename (`UAT-03`):**
   - Press `Cmd + O` to select a test folder inside Documents or a cloud drive (iCloud Drive, Google Drive, OneDrive, or Dropbox).
   - Quit and relaunch Tockslip; verify the chosen folder reopens automatically without re-prompting.
   - Press `Cmd + R` to rename a slip, then attempt a conflicting rename to verify safe non-overwriting error handling.
3. **Task 3 — Inert Anti-Phishing Editor & Layout Ergonomics (`UAT-04`, `UAT-05`, `UAT-06`):**
   - Copy a formatted link from Safari/Chrome and paste with `Cmd + V`; verify it lands as non-clickable plain text with no `"Open Link"` / `"Open URL"` right-click action.
   - Resize the sidebar right ledge, test `Cmd + Opt + S`, `Cmd + Opt + 0`, and `Cmd + + / - / 0` font zoom.
   - Close the main window with `Cmd + W` and reopen via `Cmd + N` and via the Dock icon.
4. **Task 4 — Master Boolean Search & Tags (`UAT-07`):**
   - Create one tagged note (`#project-alpha`) and one untagged note.
   - Press `Cmd + Shift + F` and test `has:tag`, `-has:tag`, `is:untagged`, `tag:project*`, `intitle:`, and `Esc` / `Return` / `Down Arrow` keyboard navigation.
5. **Task 5 — External Sync Edit & Conflict Safety (`UAT-08`):**
   - Modify an open clean note externally in TextEdit; confirm Tockslip adopts the change cleanly.
   - Edit a note simultaneously in Tockslip and TextEdit; confirm Tockslip creates **exactly one** `_conflict_HH_mm_ss.md` fork, displays an orange banner, and never loses text.
6. **Task 6 — Help Windows, Snapshots & Safe Trash (`UAT-09`, `UAT-10`):**
   - Open **Help → Search Operators & Commands Reference (`Cmd + ?`)** and **Help → Features & Usage Guide**; confirm both render full readable text.
   - Open **File → Browse Local Recovery Snapshots… (`Cmd + Shift + R`)** and restore a snapshot non-destructively as a new slip.
   - Delete a test slip with `Cmd + Backspace` and verify it appears in macOS System Trash.

---

## 3. Bug Severity Rubric
- **P0 (Blocker):** Crash, hang, data loss, silent overwrite, or sandbox launch failure.
- **P1 (Major):** Broken core shortcut, failed cloud-folder bookmark persistence, broken search filter, or blank Help/Snapshot window.
- **P2 (Minor):** Visual layout glitch, focus quirk, or unclear banner/error copy.
- **P3 (UX Suggestion):** Ergonomic or onboarding polish ideas.
