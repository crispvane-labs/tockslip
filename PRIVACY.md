# Privacy Policy — Tockslip

**Effective Date:** 2026-12-09  
**Publisher:** Tockslip Contributors

## 1. Zero-PII Air-Gapped Local-First Architecture
Tockslip is an air-gapped, offline desktop Zettelkasten slip-box and plain-text Markdown scratchpad. It operates 100% locally on your device without collecting, storing, selling, logging, or transmitting Personal Identifying Information (PII), note contents, search queries, analytics, crash telemetry, or advertising identifiers.

In the macOS App Sandbox (`App.entitlements`), both outbound and inbound network capabilities (`com.apple.security.network.client` and `com.apple.security.network.server`) are omitted, enforcing offline isolation at the operating-system kernel level.

## 2. Data Stored Locally on Your Device
- **User-Selected Notes Folder:** Plain UTF-8 `.md` files are read from and written solely to the folder explicitly selected by you via macOS `NSOpenPanel` (such as a local `Documents` folder or an OS-mounted cloud sync folder).
- **Local Recovery Snapshots & Ephemeral Index:** Rolling 5-minute plain-text recovery snapshots, window state, and search indexes remain strictly inside your local application support directory and are never uploaded by Tockslip. Notice: Tockslip never logs or persists your Master Search Box query history to disk.
- All local state can be deleted at any time by removing your local application support folder or moving notes to the macOS System Trash.

## 3. Automated Decision-Making & AI Transparency (Australia APP 1.7–1.9 & EU AI Act Art. 50)
- **Australian Privacy Act 1988 (APP 1.7–1.9 Automated Decision-Making Transparency):** Tockslip collects no personal information and does **not** use personal information in any computer program, algorithm, or AI model to make or substantially assist automated decisions affecting individual rights or interests.
- **EU AI Act Article 50:** Tockslip embeds no generative AI systems and produces no synthetic media outputs.

## 4. Legal Rights & Statutory Consumer Guarantees
- **GDPR / UK GDPR / CCPA-CPRA / Australian Privacy Principles:** Because Tockslip transmits no personal data to external servers and requires no user account, no remote user record exists to access, port, sell, or erase.
- **Australian Consumer Law (ACL):** Nothing in this Privacy Policy or the project license excludes, restricts, or modifies any non-excludable consumer guarantee or statutory right under the Competition and Consumer Act 2010 (Cth) or other applicable mandatory law.

## 5. Contact & Updates
For privacy questions, open an inquiry via the official project repository (`https://github.com/crispvane-labs/tockslip`). Material updates will be published with a revised Effective Date.
