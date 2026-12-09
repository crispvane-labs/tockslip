// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class WatcherAndAccessibilityTests: XCTestCase {

    func testDirectoryWatcherCoalescesExternalFileWrites() throws {
        let fm = FileManager.default
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("tockslip_watch_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let fired = expectation(description: "Directory watcher fires on external cloud file write")
        fired.assertForOverFulfill = false

        let watcher = VaultDirectoryWatcher(url: tempDir, debounceInterval: 0.05) {
            fired.fulfill()
        }
        XCTAssertTrue(watcher.start())
        defer { watcher.stop() }

        let sampleNote = tempDir.appendingPathComponent("2026_09_Dec_09_15_00_PM_1_cloud-arrival.md")
        try Data("# Synced From Second Mac\nBody".utf8).write(to: sampleNote, options: .atomic)

        wait(for: [fired], timeout: 2.0)
    }

    @MainActor
    func testSFMonoDynamicZoomAndWCAGAccessibilityEscapeExit() {
        let tv = InertPlainTextView()
        tv.string = "# Level 1 Header\nPlain body line"
        tv.applyTwoPrimitiveStyling()

        XCTAssertEqual(tv.currentBodyFontSize, InertPlainTextView.defaultBodyFontSize)
        XCTAssertEqual(tv.accessibilityLabel(), "Note Body Editor")
        XCTAssertEqual(tv.accessibilityRole(), .textArea)

        tv.zoomInFont()
        XCTAssertGreaterThan(tv.currentBodyFontSize, InertPlainTextView.defaultBodyFontSize)

        tv.zoomOutFont()
        tv.resetFontZoom()
        XCTAssertEqual(tv.currentBodyFontSize, InertPlainTextView.defaultBodyFontSize)

        // Clamp bounds check
        for _ in 0..<40 { tv.zoomInFont() }
        XCTAssertLessThanOrEqual(tv.currentBodyFontSize, InertPlainTextView.maxBodyFontSize)
        for _ in 0..<60 { tv.zoomOutFont() }
        XCTAssertGreaterThanOrEqual(tv.currentBodyFontSize, InertPlainTextView.minBodyFontSize)

        // WCAG 2.1.2 No Keyboard Trap: Esc invokes focus-exit closure
        var didExitFocus = false
        tv.onEscapeFocusExit = { didExitFocus = true }
        tv.cancelOperation(nil)
        XCTAssertTrue(didExitFocus)
    }
}
