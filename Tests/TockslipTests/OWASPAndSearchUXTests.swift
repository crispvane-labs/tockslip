// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import XCTest
@testable import TockslipCore

final class OWASPAndSearchUXTests: XCTestCase {

    func testOWASPSymlinkEscapeAndPathTraversalAreBlocked() throws {
        let fm = FileManager.default
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("tockslip_owasp_\(UUID().uuidString)", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("vault", isDirectory: true)
        let outsideDir = tempRoot.appendingPathComponent("outside", isDirectory: true)
        try fm.createDirectory(at: vaultDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let outsideSecret = outsideDir.appendingPathComponent("secret.md")
        try Data("Confidential outside data".utf8).write(to: outsideSecret)

        // Create malicious symlink inside vault pointing outside vault boundary
        let symlinkInsideVault = vaultDir.appendingPathComponent("2026_09_Dec_09_00_00_PM_1_evil.md")
        try fm.createSymbolicLink(at: symlinkInsideVault, withDestinationURL: outsideSecret)

        let snapDir = tempRoot.appendingPathComponent("snapshots", isDirectory: true)
        let controller = VaultFolderController(rootFolderURL: vaultDir, snapshotsFolderURL: snapDir)

        // 1. Recursive indexer must skip symlink completely
        let listed = controller.listNotes()
        XCTAssertTrue(listed.isEmpty, "Symlinks pointing outside vault must never be indexed")

        // 2. Direct read must throw permission error
        XCTAssertThrowsError(try controller.readNoteCoordinated(at: symlinkInsideVault))

        // 3. Direct trash/delete must refuse symlink outside vault
        XCTAssertThrowsError(try controller.moveNoteToSystemTrash(at: symlinkInsideVault))

        // 4. Path-traversal subfolder strings (`../outside` or `.hidden`) must be rejected
        XCTAssertThrowsError(try controller.resolveSafeSubfolderURL("../outside"))
        XCTAssertThrowsError(try controller.resolveSafeSubfolderURL(".obsidian"))

        // 5. Legitimate visible subfolder slip creation succeeds and shares global ascending `<N>`
        let legitSession = ActiveNoteSession(targetSubfolderRelativePath: "Research/Coursework")
        legitSession.buffer = "# Subfolder Note\n#bsbins404"
        legitSession.isDirty = true
        let outcome = try controller.saveSession(legitSession, allowAutoSlugRename: true)
        if case .saved(let savedURL) = outcome {
            XCTAssertTrue(savedURL.path.contains("/Research/Coursework/"))
            XCTAssertEqual(controller.listNotes(matchingQuery: "filename:Coursework has:tag").count, 1)
        } else {
            XCTFail("Expected legitimate subfolder note save to succeed")
        }
    }
}
