// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import XCTest
@testable import TockslipCore

final class SnapshotRecoveryTests: XCTestCase {

    func testRollingSnapshotsListPruneAndNonDestructiveRestore() throws {
        let fm = FileManager.default
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("tockslip_snap_\(UUID().uuidString)", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("vault", isDirectory: true)
        let snapDir = tempRoot.appendingPathComponent("snapshots", isDirectory: true)
        try fm.createDirectory(at: vaultDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let vault = VaultFolderController(
            rootFolderURL: vaultDir,
            snapshotsFolderURL: snapDir,
            snapshotIntervalSeconds: 300
        )
        let recovery = SnapshotRecoveryStore(snapshotsRootURL: snapDir)

        let baseDate = Date(timeIntervalSince1970: 1_765_270_000)
        let session = ActiveNoteSession(creationDate: baseDate)
        session.buffer = "# Paragraph Version 1\nImportant research notes before accidental deletion."
        session.isDirty = true
        _ = try vault.saveSession(session, allowAutoSlugRename: true, now: baseDate)
        let originalURL = try XCTUnwrap(session.fileURL)

        // Simulate a second snapshot 6 minutes later after edits
        let sixMinLater = baseDate.addingTimeInterval(360)
        session.buffer = "# Paragraph Version 1\nShortened edit."
        session.isDirty = true
        _ = try vault.saveSession(session, allowAutoSlugRename: false, now: sixMinLater)

        let snapshots = recovery.listAllSnapshots()
        XCTAssertEqual(snapshots.count, 2)
        // Newest snapshot is listed first; older snapshot is index 1
        let earlierSnapshot = snapshots[1]
        let earlierContent = try recovery.readSnapshotContent(earlierSnapshot)
        XCTAssertTrue(earlierContent.contains("Important research notes before accidental deletion."))

        // Non-destructive restore creates a new timestamped slip (`_2_...`) without overwriting `_1_`
        let restoredURL = try recovery.restoreSnapshotAsNewSlip(
            earlierSnapshot,
            into: vault,
            restoredAt: sixMinLater.addingTimeInterval(30)
        )
        XCTAssertNotEqual(restoredURL.standardizedFileURL, originalURL.standardizedFileURL)
        let restoredContent = try String(contentsOf: restoredURL, encoding: .utf8)
        XCTAssertEqual(restoredContent, earlierContent)

        // Verify original note on disk was NOT overwritten
        let currentOriginalContent = try String(contentsOf: originalURL, encoding: .utf8)
        XCTAssertTrue(currentOriginalContent.contains("Shortened edit."))

        // Verify bounded pruning keeps at most 1 newest snapshot per distinct note bucket (original + restored = 2 buckets)
        recovery.pruneSnapshots(maxPerNoteBucket: 1)
        let afterPrune = recovery.listAllSnapshots()
        XCTAssertEqual(afterPrune.count, 2)
        let perBucketCounts = Dictionary(grouping: afterPrune, by: \.noteBucketName).mapValues(\.count)
        XCTAssertTrue(perBucketCounts.values.allSatisfy { $0 == 1 })
    }
}
