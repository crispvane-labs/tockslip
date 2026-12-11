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

    func testActiveFileWatcherSurvivesRepeatedAtomicInodeReplacements() throws {
        let fm = FileManager.default
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("tockslip_watch_inode_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let noteURL = tempDir.appendingPathComponent("2026_11_Dec_09_44_45_PM_34_pixel-test-9.md")
        try Data("pixel test 9".utf8).write(to: noteURL, options: .atomic)

        final class ExpectationBox: @unchecked Sendable {
            private let lock = NSLock()
            private var gate: XCTestExpectation?
            func set(_ next: XCTestExpectation?) {
                lock.lock()
                gate = next
                lock.unlock()
            }
            func fulfill() {
                lock.lock()
                let current = gate
                lock.unlock()
                current?.fulfill()
            }
        }

        let box = ExpectationBox()
        let watcher = VaultDirectoryWatcher(url: tempDir, debounceInterval: 0.03, pollInterval: 0.10) {
            box.fulfill()
        }
        watcher.setActiveFileURL(noteURL)
        XCTAssertTrue(watcher.start())
        defer { watcher.stop() }

        for revision in ["pixel test 9 Logan", "pixel test 9 Logan v2", "pixel test 9"] {
            let exp = expectation(description: "Watcher fires for atomic revision \(revision)")
            exp.assertForOverFulfill = false
            box.set(exp)

            try Data(revision.utf8).write(to: noteURL, options: .atomic)
            wait(for: [exp], timeout: 2.0)
        }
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
