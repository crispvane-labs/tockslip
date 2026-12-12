# Tockslip for Android `v0.5.0` (`versionCode = 6`) — Release Notes

**Release Date:** 12 December 2026  
**Application ID:** `org.crispvane.tockslip`  
**Version:** `0.5.0` (`versionCode = 6`, `targetSdk = 36`, `minSdk = 29`)

---

## Home Screen & Lock Screen Jetpack Glance Widgets

1. **Quick Capture Slip Widget (`1×1`, `2×1`, `4×1` — Home Screen & Lock Screen):**
   - Responsive Jetpack Glance widget (`home_screen|keyguard`) providing one-tap blank slip capture (`ACTION_NEW_SLIP`) and Master Search (`ACTION_OPEN_SEARCH`) while exposing zero note content.
2. **Recent Slips Feed Widget (`4×2`, `4×3` — Home Screen & Lock Screen):**
   - Resizable Glance list (`home_screen|keyguard`) displaying the 6 most recent plain-text slips with a top-right `+` quick-capture button and one-tap deep linking straight into any note.
3. **Pinned Single Slip Widget (`2×2`, `4×2`, `4×3` — Home Screen & Lock Screen):**
   - Reconfigurable Glance card (`home_screen|keyguard`, `PinnedSlipConfigActivity`) allowing users to pin any single Markdown slip rendered in monospace plain text and tap to edit.
4. **macOS Light/Dark Aqua Styling, Zero Added Permissions & Zero Background Battery Drain:**
   - All three widgets inherit Tockslip's macOS Light Aqua (`#FFFFFF` / `#F5F5F7` / `#007AFF`) and Dark Aqua (`#1E1E1E` / `#282828` / `#0A84FF`) colour schemes (honoring both the in-app Dark Mode toggle and system theme).
   - `updatePeriodMillis="0"` with strictly event-driven `GlanceAppWidget.updateAll()` refreshes on save, delete, vault switch, and theme toggle; `AndroidManifest.xml` remains at **0** network or broad-storage permissions.
