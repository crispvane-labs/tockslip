# Tockslip for Android — Google Play & Samsung Galaxy Store Release Kit

**Baseline Verification Date:** 11 December 2026  
**Application ID:** `org.crispvane.tockslip`  
**Target Flagship:** Google Pixel 11 Pro XL (Android 17 / `API 37`, `arm64-v8a`, `2,992 × 1,344 px`, 1–120 Hz)  
**Compliance Scope:** Google Play Store, Samsung Galaxy Store parity, Australian *Privacy Act 1988* (APP 1.7–1.9 ADM), *Australian Consumer Law*, EU DSA, EU AI Act Art. 50, EU CRA Art. 14, GDPR/UK GDPR, CCPA/CPRA, and US state age laws.

---

## 1. Google Play Data Safety Form (1:1 Verified Against Binary)

Because `android/app/src/main/AndroidManifest.xml` declares **zero `<uses-permission>` entries** (omitting `INTERNET`, `ACCESS_NETWORK_STATE`, and `MANAGE_EXTERNAL_STORAGE`) and embeds zero analytics/ad SDKs:

- **Does your app collect or share any of the required user data types?** → **No**
- **Is all of the user data collected by your app encrypted in transit?** → *N/A (zero data collected or transmitted; app is air-gapped offline)*
- **Do you provide a way for users to request that their data is deleted?** → *N/A (no user accounts or remote server data exist; all files live locally on device and can be deleted in-app or by uninstalling)*
- **Privacy Policy URL:** Publish a live static Privacy Policy page matching `PRIVACY.md` (e.g., repository `PRIVACY.md` or custom-domain `/p/...` static page).

---

## 2. Store Policy, Technical & Legal Pre-Submission Checklist

### A. Google Play Technical Mandates (2026–2027)
- [ ] **Target API Level (`API 36+`):** `compileSdk = 36`, `targetSdk = 36`, `minSdk = 29` verified in `android/app/build.gradle.kts`.
- [ ] **16 KB ELF Memory Page Size (Deadline: 1 Feb 2027):** `libtockslip_jni.so` (`arm64-v8a`, `x86_64`) compiled via NDK `28.2` with `-Wl,-z,max-page-size=16384`, `useLegacyPackaging = false`, and `llvm-readelf -l` confirming `Align 0x4000`.
- [ ] **Memory & DEX Optimization (Deadline: 15 Feb 2027):** R8 full-mode shrinking (`isMinifyEnabled = true`, `isShrinkResources = true`) active; `.aab` base download verified `<= 200 MB` (target `< 10 MB`); zero heavy bitmaps in editor.
- [ ] **Zero Restricted Permissions:** Merged release `AndroidManifest.xml` verified to contain **0** `INTERNET`, `ACCESS_NETWORK_STATE`, or `MANAGE_EXTERNAL_STORAGE` permissions.
- [ ] **Deceptive Behavior & AI Compliance:** Zero government seals; zero generative AI or synthetic media (EU AI Act Art. 50 / Australia APP 1.7–1.9 non-ADM).

### B. Play Console Store Listing & Governance Declarations
- [ ] **App Access:** All functionality is available without special login/credentials (zero-account local-first app).
- [ ] **Ads:** Contains ads = **No**.
- [ ] **Content Rating (IARC):** Utility / plain-text note-taking app with zero UGC sharing, zero chat, zero network access → **Everyone / PEGI 3 / USK 0 / ACB G**.
- [ ] **Target Audience & Age Laws:** Designed as a general productivity tool (13+/general audience; not directed at children under 13); non-social offline utility.
- [ ] **EU DSA Trader Status:** Complete Trader / Non-Trader verification in Play Console before EU distribution.
- [ ] **Pixel 11 Pro XL & Store Visual Assets (Zero Alpha, EXIF Stripped):**
  - App Icon: `512 × 512 px` 32-bit PNG (EXIF stripped).
  - Feature Graphic: `1024 × 500 px` PNG/JPEG (no alpha, EXIF stripped).
  - Phone Screenshots: `1344 × 2992 px` (or 9:16 `1080 × 1920 px`) capturing: (1) Blank `< 8 ms` Line-1 editor in True Dark OLED, (2) ATX header note with tags, (3) Google Core Boolean Master Search, (4) Offline Help Catalog, (5) SAF folder & Snapshot Recovery.

---

## 3. Personal Developer Account Closed Testing Runbook (14-Day Gate)

If publishing under a **Personal Google Play Developer Account** (rather than a D-U-N-S Organization account):

1. **Upload Signed Release `.aab` to Closed Testing Track** (keep upload keystore strictly off-repo; sign locally or in a hardened secret-managed release environment).
2. **Recruit 16–20 Opted-In Testers** (buffer above the mandatory 12–20 threshold) so drop-offs do not reset the 14-day clock.
3. **Run 14 Continuous Days of Active Testing** covering:
   - Instant blank Line-1 capture & zero ghost files
   - SAF external folder selection (`ACTION_OPEN_DOCUMENT_TREE`) + SHA-256 conflict fork
   - Plain-text paste air-lock & 5-minute snapshot recovery
   - Google Core Boolean Master Search (`has:tag`, `-has:tag`, `OR`, `after:`)
   - Edge-to-Edge Pixel 11 Pro XL punch-hole/IME insets, TalkBack accessibility, and Predictive Back
4. **Apply for Production Access** and roll out via **Phased Release** (`10% → 25% → 50% → 100%`) while monitoring Play Console Android Vitals (P90 memory, crash-free rate, ANR rate).

---

## 4. Samsung Galaxy Store Parity Notes
- Binary meets Samsung Galaxy Store requirements out-of-the-box (`targetSdk >= 33`, `arm64-v8a` 64-bit, hosted + in-app Privacy Policy alignment, zero store-locked SDKs).
- If Samsung In-App Purchase or Samsung-specific SDKs are ever added in the future, configure a dedicated Gradle product flavor with distinct package ID (`org.crispvane.tockslip.samsung`) to avoid cross-store update loops.
