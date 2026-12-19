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
}
