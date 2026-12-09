// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import XCTest
@testable import TockslipCore

final class TriangulatedAuditRegressionTests: XCTestCase {
    private func makeTempVault() throws -> (vault: URL, snaps: URL, cleanup: () -> Void) {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-triangulated-\(UUID().uuidString)", isDirectory: true)
        let vault = base.appendingPathComponent("vault", isDirectory: true)
        let snaps = base.appendingPathComponent("snaps", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: snaps, withIntermediateDirectories: true)
        return (vault, snaps, { try? FileManager.default.removeItem(at: base) })
    }

    func testCleanSessionFlushAdoptsExternalEditWithoutOverwriting() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        let session = ActiveNoteSession()
        session.buffer = "# Initial\nLocal draft"
        session.isDirty = true
        guard case .saved(let savedURL) = try controller.saveSession(session, allowAutoSlugRename: false) else {
            return XCTFail("Expected initial save")
        }

        // External sync modifies file while local session is clean
        let externalText = "# Initial\nUpdated from iCloud Drive"
        try Data(externalText.utf8).write(to: savedURL, options: .atomic)

        let outcome = try controller.saveSession(session, allowAutoSlugRename: false)
        XCTAssertEqual(outcome, .adoptedExternalChange(externalText))
        XCTAssertEqual(session.buffer, externalText)
        XCTAssertFalse(session.isDirty)
        XCTAssertEqual(try String(contentsOf: savedURL, encoding: .utf8), externalText)

        // Second clean flush does not rewrite disk
        let mtimeBefore = try savedURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let second = try controller.saveSession(session, allowAutoSlugRename: false)
        XCTAssertEqual(second, .unchangedClean)
        let mtimeAfter = try savedURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        XCTAssertEqual(mtimeBefore, mtimeAfter)
    }

    func testCleanSessionFlushDoesNotResurrectExternallyDeletedFile() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        let session = ActiveNoteSession()
        session.buffer = "# Temporary\nBody"
        session.isDirty = true
        guard case .saved(let savedURL) = try controller.saveSession(session, allowAutoSlugRename: false) else {
            return XCTFail("Expected initial save")
        }

        try FileManager.default.removeItem(at: savedURL)
        let outcome = try controller.saveSession(session, allowAutoSlugRename: false)
        XCTAssertEqual(outcome, .skippedExternalDeletion)
        XCTAssertFalse(FileManager.default.fileExists(atPath: savedURL.path))
    }

    func testDirtyConflictRebindsToSingleForkAndRespects98ByteCeiling() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        let fixedNow = Date(timeIntervalSince1970: 1_796_810_000)

        let session = ActiveNoteSession(creationDate: fixedNow)
        session.buffer = "# " + String(repeating: "very-long-slip-title-", count: 6) + "\nOriginal body"
        session.isDirty = true
        guard case .saved(let originalURL) = try controller.saveSession(session, allowAutoSlugRename: true, now: fixedNow) else {
            return XCTFail("Expected initial save")
        }

        // External edit on original file
        try Data("# Remote Edit\nCloud version".utf8).write(to: originalURL, options: .atomic)

        // Local dirty edit triggers single conflict fork and rebinds session
        session.buffer += "\nLocal edit 1"
        session.isDirty = true
        guard case .conflictForked(let forkURL) = try controller.saveSession(session, allowAutoSlugRename: false, now: fixedNow) else {
            return XCTFail("Expected conflict fork")
        }
        XCTAssertLessThanOrEqual(forkURL.lastPathComponent.utf8.count, 98)
        XCTAssertEqual(session.fileURL?.standardizedFileURL, forkURL.standardizedFileURL)

        // Subsequent dirty save writes directly to forkURL without spawning a second fork
        session.buffer += "\nLocal edit 2"
        session.isDirty = true
        let followUp = try controller.saveSession(session, allowAutoSlugRename: false, now: fixedNow)
        XCTAssertEqual(followUp, .saved(forkURL))

        let allConflicts = controller.listNotes().filter { $0.filename.contains("_conflict_") }
        XCTAssertEqual(allConflicts.count, 1)

        // Same-second collision disambiguation produces distinct <= 98-byte name
        let disambiguated = TockslipCoreEngine.formatConflictFilename(
            originalFilename: String(repeating: "a", count: 90) + ".md",
            date: fixedNow,
            disambiguator: 2
        )
        XCTAssertLessThanOrEqual(disambiguated.utf8.count, 98)
        XCTAssertTrue(disambiguated.hasSuffix("_2.md"))
    }

    func testNonUTF8LegacyFilePreservedAndForkedOnEdit() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        let legacyURL = vault.appendingPathComponent("legacy-latin1.md")
        // Invalid UTF-8 byte sequence (Latin-1 café: 0x63 0x61 0x66 0xE9)
        let rawLegacyBytes = Data([0x23, 0x20, 0x63, 0x61, 0x66, 0xE9, 0x0A, 0x68, 0x65, 0x6C, 0x6C, 0x6F])
        try rawLegacyBytes.write(to: legacyURL)

        let readRes = try controller.readNoteResultCoordinated(at: legacyURL)
        XCTAssertFalse(readRes.isValidUTF8)

        let session = ActiveNoteSession(
            existingURL: legacyURL,
            content: readRes.text,
            isNonUTF8Legacy: !readRes.isValidUTF8,
            rawDiskSHA256: readRes.rawSHA256
        )
        session.buffer += "\nNew UTF-8 line"
        session.isDirty = true

        guard case .conflictForked(let forkURL) = try controller.saveSession(session, allowAutoSlugRename: false) else {
            return XCTFail("Expected non-UTF-8 legacy edit to save as UTF-8 conflict fork")
        }
        XCTAssertNotEqual(forkURL.standardizedFileURL, legacyURL.standardizedFileURL)
        XCTAssertEqual(try Data(contentsOf: legacyURL), rawLegacyBytes)
    }

    func testMissingVaultRootFailsLoudlyAndWritesEmergencySnapshot() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        try FileManager.default.removeItem(at: vault)

        let session = ActiveNoteSession()
        session.buffer = "# Important Unsaved Note"
        session.isDirty = true

        XCTAssertThrowsError(try controller.saveSession(session, allowAutoSlugRename: true))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.path))

        let emergencyURL = controller.writeEmergencySnapshot(for: session)
        XCTAssertNotNil(emergencyURL)
        if let emergencyURL {
            XCTAssertEqual(try String(contentsOf: emergencyURL, encoding: .utf8), session.buffer)
        }
    }

    func testFileSymlinkDoesNotHideSiblingMarkdownNotes() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("outside-\(UUID().uuidString).md")
        try Data("# Outside".utf8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }

        try FileManager.default.createSymbolicLink(
            at: vault.appendingPathComponent("00_escape_link.md"),
            withDestinationURL: outside
        )
        try Data("# Sibling A".utf8).write(to: vault.appendingPathComponent("a_note.md"))
        try Data("# Sibling Z".utf8).write(to: vault.appendingPathComponent("z_note.md"))

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        let listedNames = Set(controller.listNotes().map(\.filename))
        XCTAssertEqual(listedNames, ["a_note.md", "z_note.md"])
    }

    func testSearchParserFailClosesOnOversizedAndDeeplyNestedQueries() {
        let body = "# Alpha\nalpha beta"
        let oversized = String(repeating: "alpha ", count: 500)
        XCTAssertGreaterThan(oversized.utf8.count, TockslipCoreEngine.maxQueryUTF8Bytes)
        XCTAssertFalse(
            TockslipCoreEngine.matchesBooleanQuery(
                query: oversized,
                relativeFilename: "a.md",
                fallbackDateYMD: 20261210,
                body: body
            )
        )

        let deeplyNested = String(repeating: "(", count: 40) + "alpha" + String(repeating: ")", count: 40)
        XCTAssertFalse(
            TockslipCoreEngine.matchesBooleanQuery(
                query: deeplyNested,
                relativeFilename: "a.md",
                fallbackDateYMD: 20261210,
                body: body
            )
        )
    }

    func testSnapshotBucketsDisambiguateSubfoldersAndSameMillisecondWrites() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let dirA = vault.appendingPathComponent("FolderA", isDirectory: true)
        let dirB = vault.appendingPathComponent("FolderB", isDirectory: true)
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)

        let urlA = dirA.appendingPathComponent("shared.md")
        let urlB = dirB.appendingPathComponent("shared.md")
        try Data("# From A".utf8).write(to: urlA)
        try Data("# From B".utf8).write(to: urlB)

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        let fixedNow = Date(timeIntervalSince1970: 1_796_810_123.456)
        let sessionA = ActiveNoteSession(existingURL: urlA, content: "# From A")
        let sessionB = ActiveNoteSession(existingURL: urlB, content: "# From B")

        try controller.recordRollingSnapshotIfNeeded(for: sessionA, now: fixedNow, force: true)
        try controller.recordRollingSnapshotIfNeeded(for: sessionA, now: fixedNow, force: true)
        try controller.recordRollingSnapshotIfNeeded(for: sessionB, now: fixedNow, force: true)

        let store = SnapshotRecoveryStore(snapshotsRootURL: snaps)
        let all = store.listAllSnapshots()
        XCTAssertEqual(all.count, 3)
        let uniqueBuckets = Set(all.map(\.noteBucketName))
        XCTAssertEqual(uniqueBuckets.count, 2)
    }

    func testRecursiveSubfolderWatcherDetectsNestedCreationAndCleansUp() throws {
        let (vault, _, cleanup) = try makeTempVault()
        defer { cleanup() }

        let sub = vault.appendingPathComponent("Projects/Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)

        let exp = expectation(description: "Recursive watcher fires on nested subfolder edit")
        exp.assertForOverFulfill = false
        let watcher = VaultDirectoryWatcher(url: vault, debounceInterval: 0.05) {
            exp.fulfill()
        }
        XCTAssertTrue(watcher.start())
        XCTAssertEqual(watcher.watchedDirectoryCount, 3)

        let nestedFile = sub.appendingPathComponent("nested.md")
        try Data("# Nested".utf8).write(to: nestedFile)

        wait(for: [exp], timeout: 2.0)
        watcher.stop()
        XCTAssertEqual(watcher.watchedDirectoryCount, 0)
    }
}
