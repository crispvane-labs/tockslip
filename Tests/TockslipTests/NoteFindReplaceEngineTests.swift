// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import XCTest
@testable import TockslipCore

final class NoteFindReplaceEngineTests: XCTestCase {

    func testMatchRangesCaseInsensitiveAndCaseSensitive() {
        let text = "Tockslip note with tockslip and TOCKSLIP."
        let insensitive = NoteFindReplaceEngine.matchRanges(of: "tockslip", in: text, caseSensitive: false)
        XCTAssertEqual(insensitive.count, 3)

        let sensitive = NoteFindReplaceEngine.matchRanges(of: "tockslip", in: text, caseSensitive: true)
        XCTAssertEqual(sensitive.count, 1)
        XCTAssertEqual((text as NSString).substring(with: sensitive[0]), "tockslip")
    }

    func testNextAndPreviousNavigationWrapAroundCleanly() {
        let text = "cat dog cat bird cat"
        let ranges = NoteFindReplaceEngine.matchRanges(of: "cat", in: text, caseSensitive: false)
        XCTAssertEqual(ranges.count, 3)

        XCTAssertEqual(NoteFindReplaceEngine.nextMatchIndex(in: ranges, afterSelection: NSRange(location: 0, length: 0)), 0)
        XCTAssertEqual(NoteFindReplaceEngine.nextMatchIndex(in: ranges, afterSelection: ranges[0]), 1)
        XCTAssertEqual(NoteFindReplaceEngine.nextMatchIndex(in: ranges, afterSelection: ranges[2]), 0)

        XCTAssertEqual(NoteFindReplaceEngine.previousMatchIndex(in: ranges, beforeSelection: ranges[0]), 2)
        XCTAssertEqual(NoteFindReplaceEngine.previousMatchIndex(in: ranges, beforeSelection: ranges[2]), 1)
    }

    func testReplacingAllHandlesOverlappingPatternsAndUnicodeWithoutLooping() {
        let (updated, count) = NoteFindReplaceEngine.replacingAll(
            of: "a",
            with: "aa",
            in: "banana",
            caseSensitive: true
        )
        XCTAssertEqual(count, 3)
        XCTAssertEqual(updated, "baanaanaa")

        let (unicodeUpdated, unicodeCount) = NoteFindReplaceEngine.replacingAll(
            of: "筆記",
            with: "ノート",
            in: "我的筆記和筆記",
            caseSensitive: false
        )
        XCTAssertEqual(unicodeCount, 2)
        XCTAssertEqual(unicodeUpdated, "我的ノート和ノート")
    }

    func testEmptyQueryAndNoMatchReturnSafeDefaults() {
        XCTAssertTrue(NoteFindReplaceEngine.matchRanges(of: "", in: "hello").isEmpty)
        XCTAssertNil(NoteFindReplaceEngine.nextMatchIndex(in: [], afterSelection: NSRange(location: 0, length: 0)))
        let res = NoteFindReplaceEngine.replacingAll(of: "missing", with: "x", in: "hello")
        XCTAssertEqual(res.updatedText, "hello")
        XCTAssertEqual(res.replacedCount, 0)
    }
}
