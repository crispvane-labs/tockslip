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
        lines.append("  Cmd + Backspace  Move Current Slip Safely to macOS System Trash")
        lines.append("  Esc              Exit Editor Focus / Clear Active Search Box")
        return lines.joined(separator: "\n")
    }
}
