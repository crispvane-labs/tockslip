// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import XCTest
@testable import TockslipCore

final class NoteStatsCounterTests: XCTestCase {

    func testCountsAndFormattingForEmptySingleAndMultipleWords() {
        XCTAssertEqual(NoteStatsCounter.counts(for: ""), NoteTextStats(words: 0, characters: 0))
        XCTAssertEqual(NoteStatsCounter.formattedStatusText(for: ""), "0 words · 0 characters")

        XCTAssertEqual(NoteStatsCounter.counts(for: "A"), NoteTextStats(words: 1, characters: 1))
        XCTAssertEqual(NoteStatsCounter.formattedStatusText(for: "A"), "1 word · 1 character")

        XCTAssertEqual(NoteStatsCounter.counts(for: "Hello"), NoteTextStats(words: 1, characters: 5))
        XCTAssertEqual(NoteStatsCounter.formattedStatusText(for: "Hello"), "1 word · 5 characters")

        let sample = "Tockslip note\nSecond line #tag"
        let stats = NoteStatsCounter.counts(for: sample)
        XCTAssertEqual(stats.words, 5)
        XCTAssertEqual(stats.characters, sample.count)
        XCTAssertEqual(
            NoteStatsCounter.formattedStatusText(for: sample),
            "5 words · \(sample.count) characters"
        )
    }

    func testCountsHandleWhitespaceOnlyAndUnicodeSafely() {
        XCTAssertEqual(NoteStatsCounter.counts(for: "   \n\t  "), NoteTextStats(words: 0, characters: 7))
        let cjk = "你好 世界"
        let stats = NoteStatsCounter.counts(for: cjk)
        XCTAssertGreaterThanOrEqual(stats.words, 2)
        XCTAssertEqual(stats.characters, 5)
    }

    func testStatusBarPreferenceStoreDefaultsOnAndPersistsAcrossReloads() {
        let suiteName = "com.tockslip.test.statusbar.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = StatusBarPreferenceStore(defaults: defaults)
        XCTAssertTrue(store.isStatusBarVisible)

        store.isStatusBarVisible = false
        let reloaded = StatusBarPreferenceStore(defaults: defaults)
        XCTAssertFalse(reloaded.isStatusBarVisible)

        reloaded.isStatusBarVisible = true
        let third = StatusBarPreferenceStore(defaults: defaults)
        XCTAssertTrue(third.isStatusBarVisible)
    }
}
