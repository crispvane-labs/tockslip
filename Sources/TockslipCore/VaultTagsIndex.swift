// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Collects and formats a strictly alphabetical read-only index of all `#hashtag` keywords
/// found across every Markdown note in the active Tockslip notes folder.
public enum VaultTagsIndex {

    /// Scans all notes in `folderController`, deduplicates tags extracted via
    /// `TockslipCoreEngine.extractPlainTags`, and returns `#hashtag` strings sorted A–Z.
    public static func collectAlphabeticalHashtags(in folderController: VaultFolderController) -> [String] {
        var uniqueTags = Set<String>()
        let notes = folderController.listNotes(matchingQuery: "")
        for entry in notes {
            if let readRes = try? folderController.readNoteResultCoordinated(at: entry.url) {
                let tags = TockslipCoreEngine.extractPlainTags(readRes.text)
                uniqueTags.formUnion(tags)
            }
        }
        return uniqueTags
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { "#\($0)" }
    }

    /// Formats the read-only plain-text view displayed in the `Tags` window.
    public static func formattedReadOnlyTagsText(hashtags: [String]) -> String {
        var lines: [String] = [
            "# Tags (A–Z)",
            "",
            "Type any #hashtag below in plain text into the Search box in Tockslip to locate matching notes.",
            ""
        ]
        if hashtags.isEmpty {
            lines.append("No #hashtags found in your Tockslip Markdown notes folder yet.")
        } else {
            for tag in hashtags {
                lines.append(tag)
            }
        }
        return lines.joined(separator: "\n")
    }
}
