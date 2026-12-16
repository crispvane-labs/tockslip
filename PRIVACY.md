# Privacy Policy — Tockslip

**Effective Date:** 2026-12-11  
**Publisher:** Tockslip Contributors

## 1. Zero-PII Air-Gapped Local-First Architecture
Tockslip is an air-gapped, offline Zettelkasten slip-box and plain-text Markdown scratchpad for macOS and Android. It operates 100% locally on your device without collecting, storing, selling, logging, or transmitting Personal Identifying Information (PII), note contents, search queries, analytics, crash telemetry, or advertising identifiers.

- **macOS Kernel Air-Gap:** In the macOS App Sandbox (`App.entitlements`), both outbound and inbound network capabilities (`com.apple.security.network.client` and `com.apple.security.network.server`) are omitted, enforcing offline isolation at the operating-system kernel level.
- **Android Manifest Air-Gap:** In Android (`AndroidManifest.xml`), both `android.permission.INTERNET` and `android.permission.ACCESS_NETWORK_STATE` are omitted, enforcing offline isolation at the Android OS permission boundary. Tockslip never requests `MANAGE_EXTERNAL_STORAGE` (All Files Access) and disables unencrypted cloud auto-backup (`android:allowBackup="false"`).

## 2. Data Stored Locally on Your Device
- **User-Selected Notes Folder:** Plain UTF-8 `.md` files are read from and written solely to your local vault:
  - **macOS:** The folder explicitly selected by you via `NSOpenPanel` (such as a local `Documents` folder or an OS-mounted cloud sync folder).
  - **Android:** Either Tockslip's zero-permission app-private vault (`filesDir/tockslip_vault`) or an external folder you explicitly grant via the Android Storage Access Framework (`ACTION_OPEN_DOCUMENT_TREE`).
- **Local Recovery Snapshots & Ephemeral Index:** Rolling 5-minute plain-text recovery snapshots, UI state, and search indexes remain strictly inside your local device storage (`Application Support` on macOS; `noBackupFilesDir` on Android) and are never uploaded by Tockslip. Notice: Tockslip never logs or persists your Master Search Box query history to disk.
- All local state can be deleted at any time by clearing app storage, uninstalling the app, or moving notes to System Trash / deleting them via the app.

## 3. Automated Decision-Making & AI Transparency (Australia APP 1.7–1.9 & EU AI Act Art. 50)
- **Australian Privacy Act 1988 (APP 1.7–1.9 Automated Decision-Making Transparency):** Tockslip collects no personal information and does **not** use personal information in any computer program, algorithm, or AI model to make or substantially assist automated decisions affecting individual rights or interests.
- **EU AI Act Article 50:** Tockslip embeds no generative AI systems and produces no synthetic media outputs.

## 4. Legal Rights & Statutory Consumer Guarantees
- **GDPR / UK GDPR / CCPA-CPRA / Australian Privacy Principles:** Because Tockslip transmits no personal data to external servers and requires no user account, no remote user record exists to access, port, sell, or erase.
- **Australian Consumer Law (ACL):** Nothing in this Privacy Policy or the project license excludes, restricts, or modifies any non-excludable consumer guarantee or statutory right under the Competition and Consumer Act 2010 (Cth) or other applicable mandatory law.

## 5. Contact & Updates
For privacy questions, open an inquiry via the official project repository (`https://github.com/crispvane-labs/tockslip`). Material updates will be published with a revised Effective Date.

## Official Website & Legal Documentation

- **Official Website:** [https://www.crispvanelabs.com/](https://www.crispvanelabs.com/)
- **Privacy Policy:** [https://www.crispvanelabs.com/tockslip-privacy](https://www.crispvanelabs.com/tockslip-privacy)
