# AGENTS.md — TockSlip

Air-gapped, body-caret-first plain-Markdown Zettelkasten slip-box (Swift 6 AppKit for macOS, Android Kotlin shell, and portable zero-dependency Rust core).

## Core Engineering & Governance Rules (Mandatory)

- **Zero-PII Hygiene:** Never commit Personal Identifying Information (PII) in source code, comments, docs, test fixtures, screenshots/image metadata, build artifacts, or commit messages. This includes personal legal names, personal emails, street addresses, phone numbers, local OS usernames or home-directory paths, personal analytics/account IDs, or secrets/tokens.
- **Commit Identity:** Use a neutral contributor name and a GitHub `noreply` email (e.g. `Crispvane Labs Contributors <contributors@users.noreply.github.com>`).
- **Minimal Permissions & Dependencies:** Keep runtime dependencies minimal or zero where possible; request only the narrowest permissions required for the single stated purpose.
- **Security & CI Hygiene:** Pin third-party GitHub Actions to full commit SHAs, keep secrets out of version control, and never add telemetry or tracking.
- **Documentation Integrity:** Preserve existing comments, docstrings, and licence headers unrelated to your change.
- **Before Opening a PR:** Run the repository's verification commands below and confirm a clean `git status` with no untracked build/test artifacts.

## Commands

```bash
cargo test --manifest-path core/Cargo.toml  # Runs portable Rust core unit & doc tests (Linux/macOS)
```

## Repository-Specific Guidelines

- **`core/` must remain 100% pure safe Rust std (`[dependencies]` empty):** Never add third-party crates to `core/Cargo.toml` so builds stay offline-reproducible with zero supply-chain risk.
- Maintain 7-OS safe timestamped filenames, stateless ascending sequence counters, Boolean search AST, Markdown header lexer, and SHA-256 conflict detection invariants.
- Note that Swift/AppKit UI targets (`Package.swift`) require macOS/Xcode; Linux cloud agents should verify portable logic via `core/` tests.
