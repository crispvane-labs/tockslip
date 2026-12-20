// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class DataSafetyAndComplianceAuditTests: XCTestCase {
    private func makeTempVault() throws -> (vault: URL, snaps: URL, cleanup: () -> Void) {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-audit-repro-\(UUID().uuidString)", isDirectory: true)
        let vault = base.appendingPathComponent("vault", isDirectory: true)
        let snaps = base.appendingPathComponent("snaps", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: snaps, withIntermediateDirectories: true)
        return (vault, snaps, { try? FileManager.default.removeItem(at: base) })
    }

    func testConflictForkMustNotOverwriteWhenDisambiguatorsAreExhausted() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        let fixedNow = Date(timeIntervalSince1970: 1_796_810_000)
        let session = ActiveNoteSession(creationDate: fixedNow)
        session.buffer = "# Conflict Exhaustion\nOriginal"
        session.isDirty = true
        guard case .saved(let originalURL) = try controller.saveSession(session, allowAutoSlugRename: false, now: fixedNow) else {
            return XCTFail("Expected initial save")
        }

        let calendar = Calendar.current
        let baseName = TockslipCoreEngine.formatConflictFilename(
            originalFilename: originalURL.lastPathComponent,
            date: fixedNow,
            calendar: calendar
        )
        let preserved = "PRESERVED-CONFLICT-BYTES"
        try Data(preserved.utf8).write(to: vault.appendingPathComponent(baseName))
        for disambiguator in 2...999 {
            let name = TockslipCoreEngine.formatConflictFilename(
                originalFilename: originalURL.lastPathComponent,
                date: fixedNow,
                calendar: calendar,
                disambiguator: disambiguator
            )
            try Data("occupied-\(disambiguator)".utf8).write(to: vault.appendingPathComponent(name))
        }

        try Data("# Remote\nCloud".utf8).write(to: originalURL, options: .atomic)
        session.buffer += "\nLocal edit"
        session.isDirty = true

        var threw = false
        do {
            _ = try controller.saveSession(session, allowAutoSlugRename: false, now: fixedNow)
        } catch {
            threw = true
        }

        let surviving = try String(contentsOf: vault.appendingPathComponent(baseName), encoding: .utf8)
        XCTAssertEqual(surviving, preserved, "Exhausted conflict namespace must never overwrite an existing conflict fork")
        XCTAssertTrue(threw, "Exhausted conflict namespace must fail loudly instead of overwriting")
    }

    func testMoveNotesRejectsSourcesOutsideVaultRoot() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-outside-\(UUID().uuidString).md")
        try Data("# Outside vault".utf8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }

        let dest = vault.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        var threw = false
        var outcomes: [VaultFolderController.MovedNoteOutcome] = []
        do {
            outcomes = try controller.moveNotes([outside], toDestinationDirectory: dest)
        } catch {
            threw = true
        }
        let outsideStillThere = FileManager.default.fileExists(atPath: outside.path)
        XCTAssertTrue(outsideStillThere, "Notes outside the vault must not be moved")
        XCTAssertTrue(threw)
        XCTAssertTrue(outcomes.isEmpty)
    }

    func testInfoPlistMarketingVersionMatchesRelease055() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let infoPlistURL = repoRoot.appendingPathComponent("macos/Info.plist")
        let infoDict = try XCTUnwrap(NSDictionary(contentsOf: infoPlistURL) as? [String: Any])
        let shortVersion = infoDict["CFBundleShortVersionString"] as? String
        XCTAssertEqual(shortVersion, "0.5.5")
    }

    func testPrivacyManifestDeclaresUserDefaultsAndUserGrantedFileTimestampReasons() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let privacyURL = repoRoot.appendingPathComponent("macos/PrivacyInfo.xcprivacy")
        let data = try Data(contentsOf: privacyURL)
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any])
        let accessed = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        var reasonsByCategory: [String: Set<String>] = [:]
        for entry in accessed {
            let category = entry["NSPrivacyAccessedAPIType"] as? String ?? ""
            let reasons = Set((entry["NSPrivacyAccessedAPITypeReasons"] as? [String]) ?? [])
            reasonsByCategory[category] = reasons
        }
        XCTAssertEqual(reasonsByCategory["NSPrivacyAccessedAPICategoryUserDefaults"], Set(["CA92.1"]))
        XCTAssertTrue((reasonsByCategory["NSPrivacyAccessedAPICategoryFileTimestamp"] ?? []).contains("3B52.1"))
        XCTAssertTrue((reasonsByCategory["NSPrivacyAccessedAPICategoryFileTimestamp"] ?? []).contains("C617.1"))
    }

    func testAutoSlugRenameMustNotOverwriteSymlinkHiddenFromIndex() throws {
        let (vault, snaps, cleanup) = try makeTempVault()
        defer { cleanup() }

        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps)
        let fixedNow = Date(timeIntervalSince1970: 1_796_810_000)
        let session = ActiveNoteSession(creationDate: fixedNow)
        session.buffer = "Draft"
        session.isDirty = true
        guard case .saved = try controller.saveSession(session, allowAutoSlugRename: false, now: fixedNow) else {
            return XCTFail("Expected initial save")
        }

        session.buffer = "# Unique Slug Title\nBody"
        session.isDirty = true
        let desiredName = TockslipCoreEngine.formatSlipFilename(
            year: Calendar.current.component(.year, from: fixedNow),
            month: Calendar.current.component(.month, from: fixedNow),
            day: Calendar.current.component(.day, from: fixedNow),
            hour24: Calendar.current.component(.hour, from: fixedNow),
            minute: Calendar.current.component(.minute, from: fixedNow),
            second: Calendar.current.component(.second, from: fixedNow),
            sequence: session.assignedSequence ?? 1,
            rawLine1: session.buffer
        )
        let decoyTarget = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-decoy-\(UUID().uuidString).md")
        let preserved = "SYMLINK-TARGET-MUST-SURVIVE"
        try Data(preserved.utf8).write(to: decoyTarget)
        defer { try? FileManager.default.removeItem(at: decoyTarget) }
        try FileManager.default.createSymbolicLink(
            at: vault.appendingPathComponent(desiredName),
            withDestinationURL: decoyTarget
        )

        let outcome = try controller.saveSession(session, allowAutoSlugRename: true, now: fixedNow)
        XCTAssertEqual(outcome, .saved(session.fileURL!))
        let surviving = try String(contentsOf: decoyTarget, encoding: .utf8)
        XCTAssertEqual(surviving, preserved, "Auto-slug rename must never overwrite a colliding path skipped by the vault index")
    }

    @MainActor
    func testFindReplaceUndoRestoresOriginalBuffer() {
        let textView = InertPlainTextView()
        textView.allowsUndo = true
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = textView
        window.makeFirstResponder(textView)

        let original = "alpha beta alpha"
        textView.string = original
        let query = "alpha"
        let replacement = "omega"
        let currentSel = NoteFindReplaceEngine.matchRanges(of: query, in: original, caseSensitive: true)[0]
        textView.setSelectedRange(currentSel)
        if textView.shouldChangeText(in: currentSel, replacementString: replacement) {
            textView.replaceCharacters(in: currentSel, with: replacement)
            textView.didChangeText()
        }
        let afterReplace = textView.string
        textView.undoManager?.undo()
        let afterUndo = textView.string
        XCTAssertEqual(afterReplace, "omega beta alpha")
        XCTAssertEqual(afterUndo, original)
    }

    @MainActor
    func testHideMarkdownSyntaxPreservesUTF8CombiningCharactersAndCJK() {
        let textView = InertPlainTextView()
        let raw = "## Cafe\u{0301}\n圖書館 **筆記** と `code` [label](https://example.org)\n"
        textView.string = raw
        textView.hideMarkdownSyntax = true
        textView.applyTwoPrimitiveStyling()
        let hidden = textView.string
        textView.hideMarkdownSyntax = false
        textView.applyTwoPrimitiveStyling()
        let shown = textView.string
        XCTAssertEqual(hidden, raw)
        XCTAssertEqual(shown, raw)
        XCTAssertEqual(Array(hidden.utf8), Array(raw.utf8))
    }

    func testVaultPathContainmentRejectsSiblingPrefixFolders() {
        let root = URL(fileURLWithPath: "/tmp/tockslip-notes", isDirectory: true)
        let inside = root.appendingPathComponent("slip.md")
        let sibling = URL(fileURLWithPath: "/tmp/tockslip-notes-backup/slip.md")
        XCTAssertTrue(VaultFolderController.isStandardizedItem(inside, insideDirectory: root))
        XCTAssertTrue(VaultFolderController.isStandardizedItem(root, insideDirectory: root))
        XCTAssertFalse(VaultFolderController.isStandardizedItem(sibling, insideDirectory: root))
    }
}
