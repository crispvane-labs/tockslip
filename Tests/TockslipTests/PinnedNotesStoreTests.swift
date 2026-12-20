// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import XCTest
@testable import TockslipCore

final class PinnedNotesStoreTests: XCTestCase {

    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "org.crispvane.tockslip.pinnedtests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    func testPinUnpinPersistenceAndVaultIsolation() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let vaultA = URL(fileURLWithPath: "/tmp/tockslip-vault-a", isDirectory: true)
        let vaultB = URL(fileURLWithPath: "/tmp/tockslip-vault-b", isDirectory: true)
        let store = PinnedNotesStore(defaults: defaults)

        XCTAssertFalse(store.isPinned(relativePath: "note1.md", inVaultRoot: vaultA))
        store.pin(relativePath: "note1.md", inVaultRoot: vaultA)
        XCTAssertTrue(store.isPinned(relativePath: "note1.md", inVaultRoot: vaultA))
        XCTAssertFalse(store.isPinned(relativePath: "note1.md", inVaultRoot: vaultB))

        // Persists across reload
        let reloaded = PinnedNotesStore(defaults: defaults)
        XCTAssertTrue(reloaded.isPinned(relativePath: "note1.md", inVaultRoot: vaultA))

        // Rename tracking updates pinned path
        reloaded.updatePath(from: "note1.md", to: "note1-renamed.md", inVaultRoot: vaultA)
        XCTAssertFalse(reloaded.isPinned(relativePath: "note1.md", inVaultRoot: vaultA))
        XCTAssertTrue(reloaded.isPinned(relativePath: "note1-renamed.md", inVaultRoot: vaultA))

        // Unpin removes cleanly
        reloaded.unpin(relativePath: "note1-renamed.md", inVaultRoot: vaultA)
        XCTAssertFalse(reloaded.isPinned(relativePath: "note1-renamed.md", inVaultRoot: vaultA))
        XCTAssertTrue(reloaded.pinnedPaths(inVaultRoot: vaultA).isEmpty)
    }

    func testFilterPinnedReturnsOnlyPinnedNotes() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let vault = URL(fileURLWithPath: "/tmp/tockslip-vault-filter", isDirectory: true)
        let store = PinnedNotesStore(defaults: defaults)
        store.pin(relativePath: "2026_20_Dec_07_00_00_AM_2_pinned.md", inVaultRoot: vault)

        let entries = [
            VaultNoteEntry(
                url: vault.appendingPathComponent("2026_20_Dec_07_00_00_AM_1_regular.md"),
                relativePath: "2026_20_Dec_07_00_00_AM_1_regular.md",
                filename: "2026_20_Dec_07_00_00_AM_1_regular.md",
                parsedSlip: nil,
                fallbackDateYMD: 20261220,
                fallbackTimestamp: 100
            ),
            VaultNoteEntry(
                url: vault.appendingPathComponent("2026_20_Dec_07_00_00_AM_2_pinned.md"),
                relativePath: "2026_20_Dec_07_00_00_AM_2_pinned.md",
                filename: "2026_20_Dec_07_00_00_AM_2_pinned.md",
                parsedSlip: nil,
                fallbackDateYMD: 20261220,
                fallbackTimestamp: 200
            ),
        ]
        let filtered = store.filterPinned(entries, inVaultRoot: vault)
        XCTAssertEqual(filtered.map(\.relativePath), ["2026_20_Dec_07_00_00_AM_2_pinned.md"])
    }

    func testBatchPinManyAndUnpinManySupportMultiSelect() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let vault = URL(fileURLWithPath: "/tmp/tockslip-vault-batch", isDirectory: true)
        let store = PinnedNotesStore(defaults: defaults)
        let batch = ["note-a.md", "note-b.md", "note-c.md"]

        store.pinMany(relativePaths: batch, inVaultRoot: vault)
        XCTAssertEqual(store.pinnedPaths(inVaultRoot: vault), Set(batch))

        store.unpinMany(relativePaths: ["note-a.md", "note-c.md"], inVaultRoot: vault)
        XCTAssertEqual(store.pinnedPaths(inVaultRoot: vault), ["note-b.md"])
    }

    func testMovePinnedNotesToExternalFolderHandlesMultiSelectAndCollisions() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("tockslip-move-test-\(UUID().uuidString)", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("Vault", isDirectory: true)
        let destDir = tempRoot.appendingPathComponent("Archive", isDirectory: true)
        try fm.createDirectory(at: vaultDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let note1 = vaultDir.appendingPathComponent("2026_20_Dec_11_00_00_AM_1_first.md")
        let note2 = vaultDir.appendingPathComponent("2026_20_Dec_11_01_00_AM_2_second.md")
        try "First pinned note".write(to: note1, atomically: true, encoding: .utf8)
        try "Second pinned note".write(to: note2, atomically: true, encoding: .utf8)

        // Pre-seed a colliding file in destination to verify collision-safe rename.
        let existingCollision = destDir.appendingPathComponent(note1.lastPathComponent)
        try "Pre-existing archive file".write(to: existingCollision, atomically: true, encoding: .utf8)

        let controller = VaultFolderController(rootFolderURL: vaultDir)
        let outcomes = try controller.moveNotes([note1, note2], toDestinationDirectory: destDir)
        XCTAssertEqual(outcomes.count, 2)
        XCTAssertFalse(fm.fileExists(atPath: note1.path))
        XCTAssertFalse(fm.fileExists(atPath: note2.path))

        // Original colliding file must stay intact; moved note1 gets `_1.md`.
        XCTAssertEqual(try String(contentsOf: existingCollision, encoding: .utf8), "Pre-existing archive file")
        XCTAssertTrue(outcomes[0].destinationURL.lastPathComponent.hasSuffix("_1.md"))
        XCTAssertEqual(try String(contentsOf: outcomes[0].destinationURL, encoding: .utf8), "First pinned note")
        XCTAssertEqual(outcomes[1].destinationURL.lastPathComponent, note2.lastPathComponent)
        XCTAssertEqual(try String(contentsOf: outcomes[1].destinationURL, encoding: .utf8), "Second pinned note")
    }
}
