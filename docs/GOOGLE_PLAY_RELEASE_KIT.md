# Tockslip for Android (`v0.5.0`) — Google Play & Samsung Galaxy Store Release Kit

**Baseline Verification Date:** 12 December 2026  
**Application ID:** `org.crispvane.tockslip`  
**Canonical Release Version:** `0.5.0` (`versionCode = 6`)  
**Target Flagship:** Google Pixel 11 Pro XL (Android 17 / `API 37`, `arm64-v8a`, `2,992 × 1,344 px`, 1–120 Hz)  
**Compliance Scope:** Google Play Store, Samsung Galaxy Store parity, Australian *Privacy Act 1988* (APP 1.7–1.9 ADM), *Australian Consumer Law*, EU DSA, EU AI Act Art. 50, EU CRA Art. 14, GDPR/UK GDPR, CCPA/CPRA, and US state age laws.

---

## 1. Google Play Data Safety Form (1:1 Verified Against Binary)

Because `android/app/src/main/AndroidManifest.xml` declares **zero platform permissions** (no `INTERNET`, no `ACCESS_NETWORK_STATE`, no `MANAGE_EXTERNAL_STORAGE`, no storage or notification permissions) and embeds zero analytics/ad SDKs:

> **Merged-Manifest Note (Verified Against Release AAB/APK):** The source manifest has `0` `<uses-permission>` entries. The merged release manifest contains solely `org.crispvane.tockslip.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` — an app-private, signature-level permission declared by `androidx.core` to protect internal runtime receivers from other apps. It grants zero network, storage, or user-data access, is invisible to end users, and leaves all Data Safety answers below unchanged.

- **Does your app collect or share any of the required user data types?** → **No**
- **Is all of the user data collected by your app encrypted in transit?** → *N/A (zero data collected or transmitted; app is air-gapped offline)*
- **Do you provide a way for users to request that their data is deleted?** → *N/A (no user accounts or remote server data exist; all files live locally on device and can be deleted in-app or by uninstalling)*
- **Privacy Policy URL:** Publish a live static Privacy Policy page matching `PRIVACY.md` (e.g., repository `PRIVACY.md` or custom-domain `/p/...` static page).

---

## 2. Store Policy, Technical & Legal Pre-Submission Checklist

### A. Google Play Technical Mandates (2026–2027)
- [x] **Target API Level (`API 36+`):** `compileSdk = 36`, `targetSdk = 36`, `minSdk = 29`, `versionCode = 6`, `versionName = "0.5.0"` verified in `android/app/build.gradle.kts`.
- [x] **16 KB ELF Memory Page Size (Deadline: 1 Feb 2027):** `libtockslip_jni.so` (`arm64-v8a`, `x86_64`) compiled via NDK `28.2` with `-Wl,-z,max-page-size=16384`, `useLegacyPackaging = false`, `verifyJniLibs` fail-fast Gradle gate, and `llvm-readelf -l` confirming `Align 0x4000`.
- [x] **Memory & DEX Optimization (Deadline: 15 Feb 2027):** R8 full-mode shrinking (`isMinifyEnabled = true`, `isShrinkResources = true`), `DebugProbesKt.bin` / `kotlin-tooling-metadata.json` excluded, `(lastModified, size)` vault index cache, `4 MiB` max indexed file cap, and `<= 4 MB` `.aab` footprint.
- [x] **Zero Restricted Permissions:** Merged release `AndroidManifest.xml` verified via XML parser in CI to contain **0** `INTERNET`, `ACCESS_NETWORK_STATE`, or `MANAGE_EXTERNAL_STORAGE` permissions.
- [x] **Deceptive Behavior & AI Compliance:** Zero government seals; zero generative AI or synthetic media (EU AI Act Art. 50 / Australia APP 1.7–1.9 non-ADM).

### B. Play Console Store Listing & Governance Declarations
- [ ] **App Access:** All functionality is available without special login/credentials (zero-account local-first app).
- [ ] **Ads:** Contains ads = **No**.
- [ ] **Content Rating (IARC):** Utility / plain-text note-taking app with zero UGC sharing, zero chat, zero network access → **Everyone / PEGI 3 / USK 0 / ACB G**.
- [ ] **Target Audience & Age Laws:** General productivity tool (13+/general audience; not directed at children under 13); non-social offline utility.
- [ ] **EU DSA Trader Status:** Complete Trader / Non-Trader verification in Play Console before EU distribution.
- [ ] **Pixel 11 Pro XL & Store Visual Assets (Zero Alpha, EXIF Stripped):**
  - App Icon: `512 × 512 px` 32-bit PNG (EXIF stripped).
  - Feature Graphic: `1024 × 500 px` PNG/JPEG (no alpha, EXIF stripped).
  - Phone Screenshots: `1344 × 2992 px` (or 9:16 `1080 × 1920 px`).

---

## 3. Personal Developer Account Closed Testing Runbook (14-Day Gate)
1. **Upload Signed Release `.aab` (`v0.5.0`, `versionCode 6`) to Closed Testing Track** (keep upload keystore strictly off-repo).
2. **Recruit 16–20 Opted-In Testers** and run **14 continuous days** of active testing across Google Drive SAF sync, `< 8 ms` blank Line-1 capture, plain-text no-emoji filter, Master Search, Snapshot Recovery, and TalkBack accessibility.
3. **Apply for Production Access** and roll out via **Phased Release** (`10% → 25% → 50% → 100%`) while monitoring Play Console Android Vitals.

---

## 4. Samsung Galaxy Store Parity Notes
- Binary meets Samsung Galaxy Store requirements out-of-the-box (`targetSdk >= 33`, `arm64-v8a` 64-bit, hosted + in-app Privacy Policy tab, zero store-locked SDKs).
