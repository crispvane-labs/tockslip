// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class HelpReferenceWindowTests: XCTestCase {

    /// Regression test verifying that `Help -> Search Operators & Commands Reference`
    /// attaches `InertPlainTextView` with non-zero scroll-view bounds and lays out visible glyphs
    /// (preventing a blank `0 x 0` text view inside `NSScrollView`).
    @MainActor
    func testHelpReferenceScrollViewRendersNonZeroBoundsAndLaidOutCatalogText() throws {
        let helpRect = NSRect(x: 0, y: 0, width: 760, height: 560)
        let win = NSWindow(
            contentRect: helpRect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )

        let scroll = NSScrollView(frame: helpRect)
        scroll.autoresizingMask = [.width, .height]

        let textView = InertPlainTextView()
        textView.isEditable = false
        textView.string = HelpCatalog.formattedReferenceText()
        textView.applyTwoPrimitiveStyling()
        textView.configureForScrollView(scroll)

        win.contentView = scroll
        scroll.layoutSubtreeIfNeeded()

        XCTAssertGreaterThanOrEqual(textView.frame.width, 700.0)
        XCTAssertGreaterThanOrEqual(textView.frame.height, 500.0)
        XCTAssertTrue(textView.string.contains("has:tag"))
        XCTAssertTrue(textView.string.contains("is:untagged"))
        XCTAssertTrue(textView.string.contains("intitle:"))
        XCTAssertTrue(textView.string.contains("Cmd + Shift + F"))

        let container = try XCTUnwrap(textView.textContainer)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        layoutManager.ensureLayout(for: container)
        let usedRect = layoutManager.usedRect(for: container)
        XCTAssertGreaterThan(usedRect.width, 100.0)
        XCTAssertGreaterThan(usedRect.height, 150.0)
    }
}
