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
        pattern: #"(\*\*)([^\*\n]+?)(\*\*)"#,
        options: []
    )
    private static let boldUnderscoreRegex = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_])(__)([^_\n]+?)(__)(?![\p{L}\p{N}_])"#,
        options: []
    )
    private static let italicAsteriskRegex = try! NSRegularExpression(
        pattern: #"(?<!\*)(\*)([^\*\n]+?)(\*)(?!\*)"#,
        options: []
    )
    private static let italicUnderscoreRegex = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_])(_)([^_\n]+?)(_)(?![\p{L}\p{N}_])"#,
        options: []
    )
    private static let strikethroughRegex = try! NSRegularExpression(
        pattern: #"(~~)([^~\n]+?)(~~)"#,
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

    /// Extracts UTF-16 ranges for Markdown syntax delimiters to hide while preserving
    /// plain `#hashtags` and `snake_case_identifiers`.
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

        for match in atxHeaderPrefixRegex.matches(in: text, options: [], range: fullRange) {
            hidden.append(match.range(at: 1))
        }
        for match in blockquotePrefixRegex.matches(in: text, options: [], range: fullRange) {
            hidden.append(match.range(at: 1))
        }
        for match in boldAsteriskRegex.matches(in: text, options: [], range: fullRange) {
            hidden.append(match.range(at: 1))
            boldRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in boldUnderscoreRegex.matches(in: text, options: [], range: fullRange) {
            hidden.append(match.range(at: 1))
            boldRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in italicAsteriskRegex.matches(in: text, options: [], range: fullRange) {
            hidden.append(match.range(at: 1))
            italicRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in italicUnderscoreRegex.matches(in: text, options: [], range: fullRange) {
            hidden.append(match.range(at: 1))
            italicRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in strikethroughRegex.matches(in: text, options: [], range: fullRange) {
            hidden.append(match.range(at: 1))
            strikeRanges.append(match.range(at: 2))
            hidden.append(match.range(at: 3))
        }
        for match in inlineCodeRegex.matches(in: text, options: [], range: fullRange) {
            hidden.append(match.range(at: 1))
            hidden.append(match.range(at: 3))
        }
        for match in markdownLinkRegex.matches(in: text, options: [], range: fullRange) {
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
