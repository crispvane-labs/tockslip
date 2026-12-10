# Tockslip for macOS — TestFlight Beta Tester Invite & Feedback Checklist

> **Usage:** Replace `<YOUR_TESTFLIGHT_PUBLIC_LINK>` with your active App Store Connect TestFlight link once Apple Beta App Review approves the build.

---

## Ready-to-Post Volunteer Invitation (Peers / `r/macapps` / `r/AlphaAndBetaUsers`)

**Title:** `[Free / Open-Source TestFlight] Tockslip — Air-gapped, <8 ms body-caret Markdown slip-box for macOS (Swift 6 + zero-dependency Rust)`

Hi everyone,

I am looking for a small wave of volunteer Mac testers (`macOS 14.0+`, Apple Silicon or Intel) to try the TestFlight beta of **Tockslip**, a 100% free and open-source (`Apache-2.0`) plain-Markdown Zettelkasten slip-box and scratchpad.

**Why it exists:**
- Press **`Cmd + N`** and a 100% blank plain-text note opens in `< 8 ms` with the cursor already blinking at **Line 1, Column 0** (zero ghost files written until your first character).
- **Bring your own folder (`Cmd + O`):** Saves pure UTF-8 CommonMark `.md` files straight into `Documents`, `iCloud Drive`, `Google Drive`, `OneDrive`, or `Dropbox` with stateless 7-OS safe filenames (`YYYY_DD_MMM_HH_mm_ss_A_<N>_<slug>.md`).
- **Air-gapped & anti-phishing by design:** Zero network entitlements in the macOS App Sandbox, zero clickable links, plain-text `Cmd + V` air-lock, and strictly 2 visual primitives (`SF Mono` plain text + ATX `#` headers).
- **Master Boolean Search (`Cmd + Shift + F`):** Filter keywords, tagged notes (`has:tag`), and untagged notes (`-has:tag` / `is:untagged`) in memory with zero search-history logging.

**Join TestFlight Beta:**
`<YOUR_TESTFLIGHT_PUBLIC_LINK>`

**Source Code & Verification (Apache-2.0):**
`https://github.com/crispvane-labs/tockslip`

---

## 5-Minute Volunteer Tester Checklist

If you have 5 minutes, I would hugely appreciate feedback on:
1. **First Launch & `Cmd + N`:** Does the app open cleanly with the cursor blinking on Line 1 and zero unexpected permission prompts?
2. **Cloud Folder Sync (`Cmd + O`):** Point Tockslip at a test folder in iCloud Drive / Google Drive / OneDrive / Dropbox — does editing a note externally reload cleanly (or fork a single `_conflict_` file if edited simultaneously)?
3. **Window Close & Reopen (`Cmd + W` → `Cmd + N`):** Does closing the main window and pressing `Cmd + N` (or clicking the Dock icon) reopen smoothly?
4. **Master Boolean Search (`Cmd + Shift + F`) & Help Menus:** Try `has:tag`, `-has:tag`, and open **Help → Features & Usage Guide** and **Help → Search Operators & Commands Reference**.
5. **Sidebar Resizing & Snapshots:** Drag the sidebar divider (`Cmd + Opt + S` / `Cmd + Opt + 0`) and preview **File → Browse Local Recovery Snapshots… (`Cmd + Shift + R`)**.

### Quick Bug Report Template
- **macOS Version & Chip:** *(e.g., macOS 15.x, Apple M3 / Intel)*
- **Cloud Folder Used (if any):** *(Local Documents / iCloud / Google Drive / OneDrive / Dropbox)*
- **Steps to Reproduce:**
- **Expected vs. Actual Result:**
- **Any Crash Log or Screenshot (optional):**
