# Tockslip for Android `v0.4.0` (`versionCode = 4`) — Release Notes

**Release Date:** 12 December 2026  
**Application ID:** `org.crispvane.tockslip`  
**Version:** `0.4.0` (`versionCode = 4`, `targetSdk = 36`, `minSdk = 29`)

---

## macOS Light/Dark Aqua Colour Schemes & In-App Settings Toggle

1. **Authentic macOS Dark Aqua & Light Aqua Colour Schemes (`TockslipTheme.kt`):**
   - **Dark Aqua:** `#1E1E1E` editor background (`NSColor.textBackgroundColor`), `#282828` chrome/surface (`NSColor.windowBackgroundColor`), `#0A84FF` Apple `systemBlue` accent, `#F5F5F7` primary text, `#3A3A3C` elevated control surface, `#98989D` secondary label, `#FF453A` `systemRed`.
   - **Light Aqua:** `#FFFFFF` editor background (`NSColor.textBackgroundColor`), `#F5F5F7` chrome/surface (`NSColor.windowBackgroundColor`), `#007AFF` Apple `systemBlue` accent, `#1D1D1F` primary text, `#E5E5EA` control surface, `#6E6E73` secondary label, `#FF3B30` `systemRed`.
2. **In-App Settings Dark Mode Toggle (`MainActivity.kt`, `TockslipViewModel.kt`):**
   - Adds a **Dark Mode** switch (`Switch` + dynamic `DarkMode` / `LightMode` icon) inside the top-right `⋮` settings menu, persisted across launches in private `SharedPreferences` (`tockslip_ui_prefs`).
   - Dynamically updates Android edge-to-edge status and navigation bar icon contrast (`SystemBarStyle.dark` / `SystemBarStyle.light`) whenever toggled.
3. **macOS Menu Parity (`TockslipMain.swift`):**
   - Adds a persisted **View → Dark Mode** (`Option + Command + D`) toggle on macOS (`NSAppearance.Name.darkAqua` / `.aqua`).
