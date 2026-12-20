// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Live word and character counts for a plain-text Markdown note.
public struct NoteTextStats: Equatable, Sendable {
    public let words: Int
    public let characters: Int

    public init(words: Int, characters: Int) {
        self.words = words
        self.characters = characters
    }
}

/// Deterministic, Unicode-safe word and character counter for the live status bar.
public enum NoteStatsCounter {

    public static func counts(for text: String) -> NoteTextStats {
        let charCount = text.count
        guard !text.isEmpty else {
            return NoteTextStats(words: 0, characters: 0)
        }
        var wordCount = 0
        text.enumerateSubstrings(
            in: text.startIndex..<text.endIndex,
            options: [.byWords, .substringNotRequired]
        ) { _, _, _, _ in
            wordCount += 1
        }
        return NoteTextStats(words: wordCount, characters: charCount)
    }

    public static func formattedStatusText(for text: String) -> String {
        let stats = counts(for: text)
        let wordUnit = stats.words == 1 ? "word" : "words"
        let charUnit = stats.characters == 1 ? "character" : "characters"
        return "\(stats.words) \(wordUnit) · \(stats.characters) \(charUnit)"
    }
}

/// Persists whether the bottom-left Word & Character Count status bar is visible in `UserDefaults`
/// so the user's Settings preference survives app quits, macOS restarts, and shutdowns.
public final class StatusBarPreferenceStore {
    public static let showWordCharStatusBarKey = "TockslipShowWordCharStatusBarV1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isStatusBarVisible: Bool {
        get {
            if let stored = defaults.object(forKey: Self.showWordCharStatusBarKey) as? Bool {
                return stored
            }
            return true
        }
        set {
            defaults.set(newValue, forKey: Self.showWordCharStatusBarKey)
            _ = defaults.synchronize()
        }
    }
}
