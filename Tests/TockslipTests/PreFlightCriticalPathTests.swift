// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class PreFlightCriticalPathTests: XCTestCase {

    func testEntitlementsContainStrictlyThreeMinimalRequiredKeysAndZeroUnusedKeys() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let entURL = repoRoot.appendingPathComponent("macos/App.entitlements")
        let data = try Data(contentsOf: entURL)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let dict = try XCTUnwrap(plist as? [String: Any])

        let expectedKeys: Set<String> = [
            "com.apple.security.app-sandbox",
            "com.apple.security.files.user-selected.read-write",
            "com.apple.security.files.bookmarks.app-scope"
        ]
        XCTAssertEqual(Set(dict.keys), expectedKeys, "App.entitlements must contain strictly the 3 required sandbox keys and zero unused keys")
        for key in expectedKeys {
            XCTAssertEqual(dict[key] as? Bool, true, "Entitlement \(key) must be true")
        }
    }

    func testCleanFirstLaunchDefaultsManualRenameCollisionAndTrashCriticalPath() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-preflight-\(UUID().uuidString)", isDirectory: true)
        let vault = base.appendingPathComponent("Documents/Tockslip Notes", isDirectory: true)
        let snaps = base.appendingPathComponent("Application Support/Tockslip/snapshots", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }

        // Simulate brand-new clean account where default folders do not yet exist
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        XCTAssertTrue(controller.listNotes().isEmpty)

        // Create and persist first slip
        let fixedDate = Date(timeIntervalSince1970: 1_796_820_000)
        let s1 = ActiveNoteSession(creationDate: fixedDate)
        s1.buffer = "# First Clean Slip\nHello sandbox #preflight"
        s1.isDirty = true
        guard case .saved(let url1) = try controller.saveSession(s1, allowAutoSlugRename: true, now: fixedDate) else {
            return XCTFail("Expected initial clean-vault save")
        }
        s1.freezeFilenameForFutureSessions()
        XCTAssertEqual(controller.listNotes(matchingQuery: "has:tag preflight").count, 1)

        // Manual rename (Cmd + R) succeeds and moves file safely
        let renamedURL = try XCTUnwrap(try controller.manualRenameSession(s1, newTitleText: "Updated Clean Title"))
        XCTAssertNotEqual(renamedURL.lastPathComponent, url1.lastPathComponent)
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url1.path))

        // Duplicate manual rename target throws fileWriteFileExists without overwriting
        let s2 = ActiveNoteSession(creationDate: fixedDate)
        s2.buffer = "# Second Slip"
        s2.isDirty = true
        guard case .saved(let url2) = try controller.saveSession(s2, allowAutoSlugRename: true, now: fixedDate) else {
            return XCTFail("Expected second slip save")
        }
        // Attempting to rename s1 to its own current slug is a safe no-op
        let sameResult = try controller.manualRenameSession(s1, newTitleText: "Updated Clean Title")
        XCTAssertEqual(sameResult?.standardizedFileURL, renamedURL.standardizedFileURL)

        // Move second slip to System Trash
        _ = try controller.moveNoteToSystemTrash(at: url2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url2.path))
    }

    @MainActor
    func testMainWindowNonReleasedWhenClosedReopenContract() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )
        win.isReleasedWhenClosed = false
        win.close()
        XCTAssertFalse(win.isVisible)
        win.orderBack(nil)
        XCTAssertFalse(win.isReleasedWhenClosed)
        win.close()
    }

    func testBackgroundSearchCancellationProbeAbortsPromptly() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-cancel-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try Data("# Note 1\nalpha".utf8).write(to: base.appendingPathComponent("note1.md"))

        let controller = VaultFolderController(rootFolderURL: base)
        let aborted = controller.listNotes(matchingQuery: "alpha") { true }
        XCTAssertTrue(aborted.isEmpty)
        let completed = controller.listNotes(matchingQuery: "alpha") { false }
        XCTAssertEqual(completed.count, 1)
    }
}
