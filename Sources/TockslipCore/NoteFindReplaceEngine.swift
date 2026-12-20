// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Pure, deterministic UTF-16 `NSRange`-accurate Find & Replace engine for plain-text notes.
public enum NoteFindReplaceEngine {

    /// Returns all non-overlapping UTF-16 match ranges of `query` in `text`.
    public static func matchRanges(
        of query: String,
        in text: String,
        caseSensitive: Bool = false
    ) -> [NSRange] {
        guard !query.isEmpty, !text.isEmpty else { return [] }
        let nsText = text as NSString
        let totalLength = nsText.length
        let options: NSString.CompareOptions = caseSensitive ? [.literal] : [.caseInsensitive]

        var ranges: [NSRange] = []
        var searchStart = 0
        while searchStart < totalLength {
            let searchArea = NSRange(location: searchStart, length: totalLength - searchStart)
            let found = nsText.range(of: query, options: options, range: searchArea)
            if found.location == NSNotFound || found.length == 0 {
                break
            }
            ranges.append(found)
            searchStart = NSMaxRange(found)
        }
        return ranges
    }

    /// Returns the index in `ranges` of the next match at or after `NSMaxRange(selection)`,
    /// wrapping around to index `0`.
    public static func nextMatchIndex(in ranges: [NSRange], afterSelection selection: NSRange) -> Int? {
        guard !ranges.isEmpty else { return nil }
        let anchor = NSMaxRange(selection)
        if let idx = ranges.firstIndex(where: { $0.location >= anchor }) {
            return idx
        }
        return 0
    }

    /// Returns the index in `ranges` of the previous match strictly before `selection.location`,
    /// wrapping around to the last match.
    public static func previousMatchIndex(in ranges: [NSRange], beforeSelection selection: NSRange) -> Int? {
        guard !ranges.isEmpty else { return nil }
        if let idx = ranges.lastIndex(where: { $0.location < selection.location }) {
            return idx
        }
        return ranges.count - 1
    }

    /// Returns true if `selection` exactly matches `query` in `text`.
    public static func selectionMatchesQuery(
        _ selection: NSRange,
        query: String,
        in text: String,
        caseSensitive: Bool = false
    ) -> Bool {
        guard !query.isEmpty else { return false }
        let nsText = text as NSString
        guard selection.location != NSNotFound,
              selection.length > 0,
              NSMaxRange(selection) <= nsText.length else {
            return false
        }
        let slice = nsText.substring(with: selection)
        if caseSensitive {
            return slice == query
        }
        return slice.compare(query, options: [.caseInsensitive]) == .orderedSame
    }

    /// Single-pass non-overlapping Replace All (never loops infinitely even if `replacement` contains `query`).
    public static func replacingAll(
        of query: String,
        with replacement: String,
        in text: String,
        caseSensitive: Bool = false
    ) -> (updatedText: String, replacedCount: Int) {
        let ranges = matchRanges(of: query, in: text, caseSensitive: caseSensitive)
        guard !ranges.isEmpty else { return (text, 0) }
        let mutable = NSMutableString(string: text)
        for range in ranges.reversed() {
            mutable.replaceCharacters(in: range, with: replacement)
        }
        return (mutable as String, ranges.count)
    }
}
