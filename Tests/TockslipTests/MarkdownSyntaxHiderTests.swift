// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class MarkdownSyntaxHiderTests: XCTestCase {

    func testAnalyzeDetectsMarkdownSyntaxDelimitersWhilePreservingHashtagsAndSnakeCase() {
        let sample = """
        # Heading One
        Body with **bold**, *italic*, ~~strike~~, `code`, [label](https://example.com), #hashtag, and snake_case_name.
        > Quoted line
        """
        let nsSample = sample as NSString
        let analysis = MarkdownSyntaxHider.analyze(text: sample)
        let hiddenSlices = analysis.hiddenDelimiterRanges.map { nsSample.substring(with: $0) }

        XCTAssertTrue(hiddenSlices.contains("# "))
        XCTAssertTrue(hiddenSlices.contains("**"))
        XCTAssertTrue(hiddenSlices.contains("*"))
        XCTAssertTrue(hiddenSlices.contains("~~"))
        XCTAssertTrue(hiddenSlices.contains("`"))
        XCTAssertTrue(hiddenSlices.contains("["))
        XCTAssertTrue(hiddenSlices.contains("](https://example.com)"))
        XCTAssertTrue(hiddenSlices.contains("> "))

        // Ensure #hashtag and snake_case_name are NEVER treated as hidden syntax delimiters.
        let hashtagRange = nsSample.range(of: "#hashtag")
        let snakeRange = nsSample.range(of: "snake_case_name")
        for r in analysis.hiddenDelimiterRanges {
            XCTAssertEqual(NSIntersectionRange(r, hashtagRange).length, 0)
            XCTAssertEqual(NSIntersectionRange(r, snakeRange).length, 0)
        }
    }

    @MainActor
    func testHideAndShowMarkdownSyntaxPreservesUnderlyingRawTextByteForByte() {
        let textView = InertPlainTextView()
        let raw = "## Title\nSome **bold** and #tag"
        textView.string = raw

        textView.hideMarkdownSyntax = true
        textView.applyTwoPrimitiveStyling()
        XCTAssertEqual(textView.string, raw)

        let prefixColor = textView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(prefixColor, .clear)

        // Toggle back to Show Markdown Syntax -> full foreground restored
        textView.hideMarkdownSyntax = false
        textView.applyTwoPrimitiveStyling()
        XCTAssertEqual(textView.string, raw)

        let restoredColor = textView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertNotEqual(restoredColor, .clear)
    }

    func testMarkdownSyntaxPreferenceStoreDefaultsFalseAndPersistsAcrossReloads() {
        let suiteName = "com.tockslip.test.mdsyntax.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = MarkdownSyntaxPreferenceStore(defaults: defaults)
        XCTAssertFalse(store.isMarkdownSyntaxHidden)

        store.isMarkdownSyntaxHidden = true
        let reloaded = MarkdownSyntaxPreferenceStore(defaults: defaults)
        XCTAssertTrue(reloaded.isMarkdownSyntaxHidden)

        reloaded.isMarkdownSyntaxHidden = false
        let third = MarkdownSyntaxPreferenceStore(defaults: defaults)
        XCTAssertFalse(third.isMarkdownSyntaxHidden)
    }
}
