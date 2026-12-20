// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class LineNumberRulerTests: XCTestCase {

    func testLineNumberCalculatorHandlesEmptyMultilineAndTrailingNewline() {
        XCTAssertEqual(LineNumberCalculator.lineCount(for: ""), 1)
        XCTAssertEqual(LineNumberCalculator.lineStartOffsets(for: ""), [0])

        XCTAssertEqual(LineNumberCalculator.lineCount(for: "Single line"), 1)
        XCTAssertEqual(LineNumberCalculator.lineCount(for: "Line 1\nLine 2\nLine 3"), 3)
        XCTAssertEqual(LineNumberCalculator.lineCount(for: "Line 1\nLine 2\n"), 3)
        XCTAssertEqual(LineNumberCalculator.lineCount(for: "A\r\nB\r\n"), 3)
    }

    func testLineNumberPreferenceStoreDefaultsOnAndPersistsAcrossReloads() {
        let suiteName = "com.tockslip.test.linenumbers.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LineNumberPreferenceStore(defaults: defaults)
        XCTAssertTrue(store.isLineNumbersVisible)

        store.isLineNumbersVisible = false
        let reloaded = LineNumberPreferenceStore(defaults: defaults)
        XCTAssertFalse(reloaded.isLineNumbersVisible)

        reloaded.isLineNumbersVisible = true
        let third = LineNumberPreferenceStore(defaults: defaults)
        XCTAssertTrue(third.isLineNumbersVisible)
    }

    @MainActor
    func testLineNumberRulerViewAttachesAndScalesThicknessForLargeNotes() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        let textView = InertPlainTextView()
        scrollView.documentView = textView
        textView.configureForScrollView(scrollView)

        let ruler = LineNumberRulerView(scrollView: scrollView, textView: textView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        XCTAssertTrue(scrollView.rulersVisible)
        XCTAssertGreaterThanOrEqual(ruler.ruleThickness, 44.0)

        let initialThickness = ruler.ruleThickness
        textView.string = (1...1200).map { "Line \($0)" }.joined(separator: "\n")
        ruler.refreshLineNumbers()
        XCTAssertGreaterThanOrEqual(ruler.ruleThickness, initialThickness)

        scrollView.rulersVisible = false
        XCTAssertFalse(scrollView.rulersVisible)
    }
}
