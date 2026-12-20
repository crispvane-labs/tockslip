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

    /// Generates a clean, zero-PII default Markdown filename for saving the Tags list.
    public static func defaultExportFilename(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "Tockslip_Tags_\(formatter.string(from: date)).md"
    }

    /// Ensures the destination URL carries a `.md` extension when saving the Tags list.
    public static func resolvedMarkdownExportURL(for url: URL) -> URL {
        if url.pathExtension.lowercased() == "md" {
            return url
        }
        return url.appendingPathExtension("md")
    }

    /// Atomically saves the Tags list as a UTF-8 Markdown note at `destinationURL`.
    ///
    /// When `destinationURL` already ends in `.md` it is exactly the location the user confirmed in
    /// the save panel (including any "Replace?" prompt), so it is written as-is. When the extension
    /// is missing, `.md` is appended; that derived path was never shown to or confirmed by the user,
    /// so it is created exclusively and an existing file there is never replaced
    /// (`CocoaError.fileWriteFileExists` is thrown instead).
    @discardableResult
    public static func saveTagsMarkdown(_ markdown: String, to destinationURL: URL) throws -> URL {
        let finalURL = resolvedMarkdownExportURL(for: destinationURL)
        let data = Data(markdown.utf8)
        if finalURL == destinationURL {
            try data.write(to: finalURL, options: [.atomic])
        } else {
            try data.write(to: finalURL, options: [.withoutOverwriting])
        }
        return finalURL
    }
}
