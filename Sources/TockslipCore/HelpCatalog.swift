// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation

public struct SearchOperatorHelpItem: Equatable, Sendable {
    public let category: String
    public let syntax: String
    public let insertTemplate: String
    public let summary: String
    public let example: String
}

/// Gate 20 & Gate 22: 100% Zero-PII static command catalog for the native offline macOS `Help` menu.
/// Never logs, caches, or persists private user search queries.
public enum HelpCatalog {
    public static let operators: [SearchOperatorHelpItem] = [
        SearchOperatorHelpItem(
            category: "Core Boolean",
            syntax: "term1 term2  /  term1 AND term2",
            insertTemplate: "AND ",
            summary: "Matches notes containing all specified keywords.",
            example: "koha z3950"
        ),
        SearchOperatorHelpItem(
            category: "Core Boolean",
            syntax: "term1 OR term2",
            insertTemplate: "OR ",
            summary: "Matches notes containing either keyword (uppercase OR, or |).",
            example: "koha OR alma"
        ),
        SearchOperatorHelpItem(
            category: "Core Boolean",
            syntax: "-term  /  -\"phrase\"  /  -(...)",
            insertTemplate: "-",
            summary: "Excludes notes matching the term, phrase, group, or operator (no space after -).",
            example: "cataloguing -draft"
        ),
        SearchOperatorHelpItem(
            category: "Core Boolean",
            syntax: "\"exact phrase\"",
            insertTemplate: "\"\"",
            summary: "Matches the exact contiguous phrase.",
            example: "\"marc 21 record\""
        ),
        SearchOperatorHelpItem(
            category: "Core Boolean",
            syntax: "( ... )",
            insertTemplate: "()",
            summary: "Groups boolean expressions to control evaluation precedence.",
            example: "(koha OR folio) -archive"
        ),
        SearchOperatorHelpItem(
            category: "Wildcard",
            syntax: "prefix*",
            insertTemplate: "*",
            summary: "Matches words beginning with the given prefix.",
            example: "librar*"
        ),
        SearchOperatorHelpItem(
            category: "Tagged & Untagged",
            syntax: "has:tag",
            insertTemplate: "has:tag",
            summary: "Filters to all notes containing at least one CommonMark plain-text tag.",
            example: "has:tag after:2026-12-01"
        ),
        SearchOperatorHelpItem(
            category: "Tagged & Untagged",
            syntax: "-has:tag  (alias: is:untagged)",
            insertTemplate: "-has:tag",
            summary: "Filters to all untagged notes (notes containing zero tags).",
            example: "-has:tag"
        ),
        SearchOperatorHelpItem(
            category: "Tagged & Untagged",
            syntax: "tag:<name>  (or #<name>)",
            insertTemplate: "tag:",
            summary: "Matches a specific CommonMark no-space tag (#book-notes, #book_notes, #library/koha; supports tag:prefix*).",
            example: "tag:library/*"
        ),
        SearchOperatorHelpItem(
            category: "Tagged & Untagged",
            syntax: "-tag:<name>  (or -#<name>)",
            insertTemplate: "-tag:",
            summary: "Excludes notes containing a specific tag token.",
            example: "has:tag -tag:archive"
        ),
        SearchOperatorHelpItem(
            category: "Structure & Dates",
            syntax: "intitle:<term>  (alias: inheader:)",
            insertTemplate: "intitle:",
            summary: "Matches ATX Markdown Headers (# .. ######) or Line 1 / filename slug.",
            example: "intitle:\"weekly review\""
        ),
        SearchOperatorHelpItem(
            category: "Structure & Dates",
            syntax: "filename:<term>",
            insertTemplate: "filename:",
            summary: "Matches against the .md filename or subfolder path.",
            example: "filename:2026_09_Dec"
        ),
        SearchOperatorHelpItem(
            category: "Structure & Dates",
            syntax: "after:YYYY-MM-DD",
            insertTemplate: "after:",
            summary: "Matches notes created on or after YYYY-MM-DD.",
            example: "after:2026-01-01"
        ),
        SearchOperatorHelpItem(
            category: "Structure & Dates",
            syntax: "before:YYYY-MM-DD",
            insertTemplate: "before:",
            summary: "Matches notes created on or before YYYY-MM-DD.",
            example: "before:2026-12-31"
        )
    ]

    public static func formattedReferenceText() -> String {
        var lines: [String] = [
            "TOCKSLIP — MASTER SEARCH OPERATORS & KEYBOARD COMMANDS",
            "======================================================",
            "",
            "PLAIN-TEXT TAG RULE (100% COMMONMARK COMPLIANT):",
            "Write tags inside notes as single no-space tokens prefixed with #:",
            "  #koha   #book-notes   #book_notes   #library/koha",
            "(Spaces inside tags are intentionally unsupported so .md files stay 100% CommonMark-clean.",
            " Headers '# Heading', numbers '#1', code 'C#', and URL anchors 'page#top' are never misread as tags.)",
            "",
            "TYPED MASTER SEARCH BOX COMMANDS (NO SPACE AFTER ':' OR '-'):",
            ""
        ]

        for item in operators {
            lines.append("[\(item.category)]  \(item.syntax)")
            lines.append("  Meaning : \(item.summary)")
            lines.append("  Example : \(item.example)")
            lines.append("")
        }

        lines.append("KEYBOARD SHORTCUTS:")
        lines.append("  Cmd + N          Create New Slip (Empty Line 1, Caret Blinking in Body)")
        lines.append("  Cmd + Shift + F  Focus Master Search Box (Search & Filter All Slips)")
        lines.append("  Cmd + F          Find Literal Text Inside Current Open Slip")
        lines.append("  Cmd + R          Manually Rename Current Slip Filename Slug")
        lines.append("  Cmd + Shift + R  Browse & Restore Local 5-Minute Recovery Snapshots")
        lines.append("  Cmd + O          Select Notes Folder (Documents / iCloud / Google Drive / OneDrive / Dropbox)")
        lines.append("  Cmd + + / - / 0  Zoom In / Zoom Out / Reset SF Mono Font Size")
        lines.append("  Cmd + Opt + S    Toggle Notes Sidebar (Hide / Show)")
        lines.append("  Cmd + Opt + 0    Reset Notes Sidebar Width to Default (300 pt)")
        lines.append("  Cmd + W          Close Main Window (Reopen via Dock Icon or Cmd + N)")
        lines.append("  Cmd + Backspace  Move Current Slip Safely to macOS System Trash")
        lines.append("  Esc              Exit Editor Focus / Clear Active Search Box")
        return lines.joined(separator: "\n")
    }

    public static func formattedFeaturesAndUsageGuideText() -> String {
        let sections: [String] = [
            "# Tockslip — Complete Features & Usage Guide",
            "",
            "Platform: macOS 14.0+ (Universal arm64 Apple Silicon + x86_64 Intel)",
            "Architecture: Native Swift 6 / AppKit (NSTextView) + Zero-Dependency Portable Rust Core",
            "License: Apache License 2.0 (100% Free & Open Source)",
            "",
            "## 1. Quick-Start Keyboard Shortcuts & Menu Access",
            "",
            "  Cmd + N          Create New Empty Slip (Body Caret at Line 1, Col 0)   [File -> New Unique Slip]",
            "  Cmd + O          Select Notes Folder (Local or Cloud-Synced Drive)     [File -> Select Notes Folder...]",
            "  Cmd + R          Rename Current Slip Slug Manually                     [File -> Rename Current Slip Slug...]",
            "  Cmd + Shift + R  Browse & Restore 5-Minute Recovery Snapshots          [File -> Browse Local Recovery Snapshots...]",
            "  Cmd + W          Close Main Window (Reopen via Dock or Cmd + N)        [File -> Close Window]",
            "  Cmd + Backspace  Move Current Slip Safely to macOS System Trash        [File -> Move Slip to Trash]",
            "  Cmd + Shift + F  Focus Master Boolean Search Box (All Slips)           [Edit -> Master Boolean Search All Slips...]",
            "  Cmd + F          Find Literal Text Inside Current Open Slip            [Edit -> Find in Current Slip...]",
            "  Cmd + V          Paste as Pure UTF-8 Plain Text (Strips Links)         [Edit -> Paste Plain Text]",
            "  Cmd + Opt + S    Toggle Notes Sidebar (Hide / Show)                    [View -> Toggle Notes Sidebar]",
            "  Cmd + Opt + 0    Reset Sidebar Width to Default (300 pt)               [View -> Reset Sidebar Width]",
            "  Mouse Drag       Resize Sidebar Right Ledge (220 pt to 62% width)      [12 pt Vertical Divider Handle]",
            "  Cmd + + / - / 0  Zoom In / Zoom Out / Reset SF Mono Font Size          [View -> Zoom In / Out / Actual Size]",
            "  Cmd + ?          Search Operators & Commands Reference                 [Help -> Search Operators & Commands Reference]",
            "  Help Menu        Tockslip Features & Usage Guide                       [Help -> Features & Usage Guide]",
            "  Help Submenu     Insert Typed Search Operator Template                 [Help -> Insert Typed Search Operator]",
            "  Esc              Exit Editor Focus / Clear Active Search Box           [Keyboard Navigation]",
            "  Return / Down    Open Top Search Match / Move Into Notes List          [Inside Master Search Box]",
            "",
            "## 2. Core Note-Taking & Stateless 7-OS File Management",
            "",
            "### Instant Empty Body-Caret Capture (Cmd + N)",
            "Opens a 100% blank plain-text buffer (0 pre-filled '# ' characters) with the cursor blinking immediately at Line 1, Column 0 (< 8 ms target). Nothing is written to disk until you type or paste your first non-empty character—leaving zero empty ghost files.",
            "",
            "### Stateless Timestamped + Ascending Filenames",
            "Format: YYYY_DD_MMM_HH_mm_ss_A_<N>_<slug>.md (example: 2026_09_Dec_05_51_22_PM_1_koha-z39-50-checklist.md).",
            "Ascending <N> is computed statelessly as max(existing_N) + 1 from the folder with zero hidden counter files. After a 1.5 s typing pause during initial creation, Tockslip derives a lowercase-hyphenated Unicode NFC slug from Line 1 without stealing cursor focus, then freezes the filename permanently on session close (use Cmd + R to rename manually).",
            "",
            "### 7-OS Safe Naming & Bring-Your-Own Cloud Folder (Cmd + O)",
            "Slugs are bounded to <= 64 UTF-8 bytes (total filename <= 98 bytes) on valid extended grapheme boundaries—preserving English and Mandarin/CJK intact while stripping Bidi spoofing overrides (U+202E), control codes, forbidden symbols, and Windows reserved device names (CON..LPT9). Store pure UTF-8 CommonMark .md files in Documents, iCloud Drive, Google Drive, OneDrive, or Dropbox. Visible subfolders are indexed non-destructively while hidden dot-folders (.*) and symlink/path-traversal escapes are blocked.",
            "",
            "## 3. Cybersecurity-Hardened Inert Plain-Text Editor",
            "",
            "### Strictly 2 Visual Primitives",
            "Native SF Mono (1.6x line height with PingFang CJK fallback) renders strictly Plain UTF-8 Text and ATX Markdown Headers (# through ######)—with zero word/character/note counters, zero tag sidebars, and zero floating popups.",
            "",
            "### Kernel Air-Gapped & Anti-Phishing Sanctuary",
            "Both outbound and inbound macOS App Sandbox network entitlements (com.apple.security.network.client and .server) are omitted. Auto-linkification, DataDetectors, smart quotes/dashes, text replacement, visual emoji/emoticon conversion, and auto-completion are disabled; Cmd + V forces pure UTF-8 plain text (preserving literal ASCII emoticons like ':)' without converting to visual emoticons); right-click menus scrub 'Open Link', 'Open URL', 'Substitutions', and 'Emoji & Symbols' actions.",
            "",
            "## 4. Google Core Boolean Master Search & CommonMark Plain Tags",
            "",
            "Write tags as single no-space CommonMark tokens prefixed with # (#koha, #book-notes, #book_notes, #library/koha). Spaces inside tags are intentionally unsupported; ATX headers ('# Heading'), numbers ('#1'), code ('C#'), and URL anchors ('page#top') are never misread as tags. Legacy YAML 'tags:' arrays are indexed read-only.",
            "",
            "Master Search Box (Cmd + Shift + F) evaluates queries strictly in volatile memory (zero search-history logging on disk):",
            "  AND / space      koha z3950                   Matches all terms",
            "  OR / |           koha OR alma                 Matches either term",
            "  - (exclude)      cataloguing -draft           Excludes matching notes",
            "  \"exact phrase\"   \"marc 21 record\"             Exact contiguous phrase",
            "  ( ... )          (koha OR folio) -archive     Boolean grouping",
            "  prefix*          librar*                      Prefix wildcard",
            "  has:tag          has:tag after:2026-12-01     All tagged notes",
            "  -has:tag         is:untagged                  All untagged notes",
            "  tag:<name>       tag:library/*  or  #koha     Specific tag or prefix",
            "  -tag:<name>      has:tag -tag:archive         Exclude specific tag",
            "  intitle:<term>   intitle:\"weekly review\"      Headers / Line 1 / slug",
            "  filename:<term>  filename:2026_09_Dec         Filename or subfolder path",
            "  after: / before: after:2026-01-01             Date range (YYYY-MM-DD)",
            "",
            "## 5. Resilience, Sync Safety & Accessibility",
            "",
            "- Live Recursive Folder & Open-File Watcher: Observes the vault root, visible subfolders (capped at 256 folders to bound file descriptors), and the currently open slip for in-place external edits (0.25 s debounce).",
            "- SHA-256 Collision Guard & Single Conflict Fork: Cleanly adopts external changes without rewriting disk when unchanged locally, never resurrects externally deleted files, and forks a single <= 98-byte ..._conflict_<HH_mm_ss>.md copy (rebound as active session) when both local and disk versions changed. Legacy non-UTF-8 files are never overwritten in place.",
            "- Loud Save-Failure Banner & Emergency Recovery: If a cloud folder becomes unavailable or read-only, Tockslip displays a high-contrast NOT SAVED banner and writes an emergency local recovery copy under Application Support.",
            "- Bounded Boolean Search Parser: Master Search runs asynchronously off the main thread and fail-closes queries exceeding 2,048 UTF-8 bytes or 32 parenthesis nesting levels.",
            "- 5-Minute Rolling Local Recovery Snapshots (Cmd + Shift + R): Stored strictly in local Application Support (never uploaded) in path-hashed buckets; preview and restore non-destructively as a new slip.",
            "- Safe System Trash Delete (Cmd + Backspace): Moves slips to macOS System Trash via FileManager.trashItem.",
            "- WCAG 2.2 AA Accessibility: Full keyboard navigation, AppKit VoiceOver labels, Esc focus exit, resizable sidebar, and dynamic SF Mono zoom."
        ]
        return sections.joined(separator: "\n")
    }
}
