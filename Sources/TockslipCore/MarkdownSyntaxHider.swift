// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation

/// Persists whether Markdown syntax delimiters are visually hidden in the note editor
/// (`UserDefaults`, defaulting to `false` so raw Markdown is shown until toggled on).
public final class MarkdownSyntaxPreferenceStore {
    public static let hideMarkdownSyntaxKey = "TockslipHideMarkdownSyntaxV1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isMarkdownSyntaxHidden: Bool {
        get {
            defaults.bool(forKey: Self.hideMarkdownSyntaxKey)
        }
        set {
            defaults.set(newValue, forKey: Self.hideMarkdownSyntaxKey)
            _ = defaults.synchronize()
        }
    }
}

/// Non-destructive Markdown syntax delimiter detector & visual hider.
/// Underlying UTF-8 note text is NEVER modified; syntax tokens are visually collapsed via
/// `NSTextStorage` attributes when `hideMarkdownSyntax` is enabled.
public enum MarkdownSyntaxHider {

    public struct SyntaxHighlightResult: Equatable, Sendable {
        public let hiddenDelimiterRanges: [NSRange]
        public let boldContentRanges: [NSRange]
        public let italicContentRanges: [NSRange]
        public let strikethroughContentRanges: [NSRange]
    }

    private static let atxHeaderPrefixRegex = try! NSRegularExpression(
        pattern: #"(?m)^(#{1,6}[ \t]+)"#,
        options: []
    )
    private static let blockquotePrefixRegex = try! NSRegularExpression(
        pattern: #"(?m)^(>[ \t]?)"#,
        options: []
    )
    private static let boldAsteriskRegex = try! NSRegularExpression(
        pattern: #"(\*\*)(?=\S)([^\*\n]+?)(?<=\S)(\*\*)"#,
        options: []
    )
    private static let boldUnderscoreRegex = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_])(__)(?=\S)([^_\n]+?)(?<=\S)(__)(?![\p{L}\p{N}_])"#,
        options: []
    )
    private static let italicAsteriskRegex = try! NSRegularExpression(
        pattern: #"(?<![\*\\])(\*)(?=[^\s\*])([^\*\n]+?)(?<=[^\s\*])(\*)(?!\*)"#,
        options: []
    )
    private static let italicUnderscoreRegex = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_])(_)(?=[^\s_])([^_\n]+?)(?<=[^\s_])(_)(?![\p{L}\p{N}_])"#,
        options: []
    )
    private static let strikethroughRegex = try! NSRegularExpression(
        pattern: #"(~~)(?=\S)([^~\n]+?)(?<=\S)(~~)"#,
        options: []
    )
    private static let inlineCodeRegex = try! NSRegularExpression(
        pattern: #"(`)([^`\n]+?)(`)"#,
        options: []
    )
    private static let markdownLinkRegex = try! NSRegularExpression(
        pattern: #"(\[)([^\[\]\n]+)(\]\([^\)\n]+\))"#,
        options: []
    )

    /// UTF-16 ranges of fenced code blocks (``` or ~~~), from the opening fence line through the
    /// closing fence line (or the end of the text when the fence is never closed). Nothing inside a
    /// fence is Markdown: a shell comment such as `# install` must keep its `#` visible.
    static func fencedCodeBlockRanges(in nsText: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        let length = nsText.length
        var index = 0
        var openStart: Int?
        var openMarker: unichar = 0
        var openRun = 0
        while index < length {
            let lineRange = nsText.lineRange(for: NSRange(location: index, length: 0))
            var cursor = lineRange.location
            let lineEnd = NSMaxRange(lineRange)
            var indent = 0
            while cursor < lineEnd, nsText.character(at: cursor) == 0x20, indent < 3 {
                cursor += 1
                indent += 1
            }
            var run = 0
            var marker: unichar = 0
            if cursor < lineEnd {
                let first = nsText.character(at: cursor)
                if first == 0x60 || first == 0x7E {
                    marker = first
                    while cursor < lineEnd, nsText.character(at: cursor) == marker {
                        cursor += 1
                        run += 1
                    }
                }
            }
            if run >= 3 {
                if let start = openStart {
                    if marker == openMarker, run >= openRun {
                        ranges.append(NSRange(location: start, length: lineEnd - start))
                        openStart = nil
                    }
                } else {
                    openStart = lineRange.location
                    openMarker = marker
                    openRun = run
                }
            }
            if lineEnd <= index { break }
            index = lineEnd
        }
        if let start = openStart {
            ranges.append(NSRange(location: start, length: length - start))
        }
        return ranges
    }

    private static func intersects(_ range: NSRange, anyOf protected: [NSRange]) -> Bool {
        for candidate in protected where NSIntersectionRange(range, candidate).length > 0 {
            return true
        }
        return false
    }

    /// Extracts UTF-16 ranges for Markdown syntax delimiters to hide while preserving
    /// plain `#hashtags` and `snake_case_identifiers`.
    ///
    /// Literal text is never mistaken for syntax: emphasis delimiters must hug non-whitespace
    /// (`2 * 3 * 4` and `a _ b _ c` stay fully visible), and nothing inside a fenced code block or an
    /// inline code span is treated as Markdown (`` `a * b * c` `` and `` `__init__` `` stay intact).
    public static func analyze(text: String) -> SyntaxHighlightResult {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard fullRange.length > 0 else {
            return SyntaxHighlightResult(
                hiddenDelimiterRanges: [],
                boldContentRanges: [],
                italicContentRanges: [],
                strikethroughContentRanges: []
            )
        }

        var hidden: [NSRange] = []
        var boldRanges: [NSRange] = []
        var italicRanges: [NSRange] = []
        var strikeRanges: [NSRange] = []

        let fenced = fencedCodeBlockRanges(in: nsText)
        var inlineCodeMatches: [NSTextCheckingResult] = []
        for match in inlineCodeRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: fenced) {
            inlineCodeMatches.append(match)
        }
        let protected = fenced + inlineCodeMatches.map(\.range)

        for match in atxHeaderPrefixRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: fenced) {
            hidden.append(match.range(at: 1))
        }
        for match in blockquotePrefixRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: fenced) {
            hidden.append(match.range(at: 1))
        }
        for match in boldAsteriskRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: protected) {
            hidden.append(match.range(at: 1))
            boldRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in boldUnderscoreRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: protected) {
            hidden.append(match.range(at: 1))
            boldRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in italicAsteriskRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: protected) {
            hidden.append(match.range(at: 1))
            italicRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in italicUnderscoreRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: protected) {
            hidden.append(match.range(at: 1))
            italicRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in strikethroughRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: protected) {
            hidden.append(match.range(at: 1))
            strikeRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in inlineCodeMatches {
            hidden.append(match.range(at: 1))
            hidden.append(match.range(at: 3))
        }
        for match in markdownLinkRegex.matches(in: text, options: [], range: fullRange)
        where !intersects(match.range, anyOf: protected) {
            hidden.append(match.range(at: 1))
            hidden.append(match.range(at: 3))
        }

        return SyntaxHighlightResult(
            hiddenDelimiterRanges: hidden,
            boldContentRanges: boldRanges,
            italicContentRanges: italicRanges,
            strikethroughContentRanges: strikeRanges
        )
    }

    public static func syntaxDelimiterRanges(in text: String) -> [NSRange] {
        analyze(text: text).hiddenDelimiterRanges
    }

    @MainActor
    public static func applyHiddenSyntaxAttributes(
        to storage: NSTextStorage,
        fullText: String,
        baseBodyFont: NSFont
    ) {
        let totalLength = (fullText as NSString).length
        guard totalLength > 0 else { return }
        let analysis = analyze(text: fullText)

        let boldFont = NSFontManager.shared.convert(baseBodyFont, toHaveTrait: .boldFontMask)
        let italicFont = NSFontManager.shared.convert(baseBodyFont, toHaveTrait: .italicFontMask)
        let hiddenFont = NSFont.systemFont(ofSize: 0.01)

        for range in analysis.boldContentRanges where NSMaxRange(range) <= totalLength {
            storage.addAttribute(.font, value: boldFont, range: range)
        }
        for range in analysis.italicContentRanges where NSMaxRange(range) <= totalLength {
            storage.addAttribute(.font, value: italicFont, range: range)
        }
        for range in analysis.strikethroughContentRanges where NSMaxRange(range) <= totalLength {
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        }
        for range in analysis.hiddenDelimiterRanges where NSMaxRange(range) <= totalLength {
            storage.addAttributes(
                [
                    .font: hiddenFont,
                    .foregroundColor: NSColor.clear
                ],
                range: range
            )
        }
    }
}
