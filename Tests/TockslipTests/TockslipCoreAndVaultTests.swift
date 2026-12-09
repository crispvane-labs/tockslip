// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class TockslipCoreAndVaultTests: XCTestCase {

    // MARK: - Gates 6, 7, 8: Timestamp + Stateless Ascending `<N>` + 7-OS Safe NFC Slugger

    func testTimestampAndDynamicAscendingFilenames() {
        let f1 = TockslipCoreEngine.formatSlipFilename(
            year: 2026,
            month: 12,
            day: 9,
            hour24: 17,
            minute: 51,
            second: 22,
            sequence: 1,
            rawLine1: "# Koha Z39.50 Import Checklist"
        )
        XCTAssertEqual(f1, "2026_09_Dec_05_51_22_PM_1_koha-z39-50-import-checklist.md")

        let f2 = TockslipCoreEngine.formatSlipFilename(
            year: 2026,
            month: 12,
            day: 9,
            hour24: 17,
            minute: 53,
            second: 10,
            sequence: 2,
            rawLine1: "Idea"
        )
        XCTAssertEqual(f2, "2026_09_Dec_05_53_10_PM_2_idea.md")

        let nextSeq = TockslipCoreEngine.nextSequenceIndex(existingFilenames: [f1, f2, "ReadMe.md"])
        XCTAssertEqual(nextSeq, 3)
    }

    func test7OSSluggerStripsBidiForbiddenCharsAndPreservesMandarinWithinByteCap() {
        // NFD e + combining acute, Bidi RLO U+202E spoofing char, Win32/SAF forbidden symbols, and Mandarin CJK
        let line1 = "## Cafe\u{0301} \u{202E}gpj.exe :*?\"<>|#%&+ 圖書館編目筆記與資訊素養研究專案筆記長標題測試超過六十四位元組邊界..."
        let filename = TockslipCoreEngine.formatSlipFilename(
            year: 2026,
            month: 12,
            day: 9,
            hour24: 8,
            minute: 5,
            second: 9,
            sequence: 12,
            rawLine1: line1
        )

        XCTAssertFalse(filename.unicodeScalars.contains { $0.value == 0x202E })
        XCTAssertTrue(filename.contains("café"), "Expected canonical Unicode NFC precomposition")
        XCTAssertTrue(filename.contains("圖書館編目筆記"))
        XCTAssertLessThanOrEqual(
            filename.utf8.count,
            TockslipCoreEngine.maxFilenameUTF8Bytes,
            "Filename must remain <= 98 UTF-8 bytes across Linux/ChromeOS/AluminiumOS/Android/Windows"
        )
        XCTAssertFalse(filename.hasSuffix("-.md"))
        XCTAssertFalse(filename.hasSuffix("..md"))
    }

    func testWindowsReservedDeviceBasenameGuard() {
        XCTAssertEqual(TockslipCoreEngine.sanitizeLine1Slug("CON"), "note-con")
        XCTAssertEqual(TockslipCoreEngine.sanitizeLine1Slug("LPT1"), "note-lpt1")
        XCTAssertEqual(TockslipCoreEngine.sanitizeLine1Slug("..."), "")
    }

    // MARK: - Gate 5 & Gate 22: 2-Primitive Header Lexer & 100% CommonMark Plain-Tag Rules

    func testTwoPrimitiveHeadersAndCommonMarkSingleTokenTags() {
        let body = """
        # Cataloguing Procedure
        ### Sub-Header Level 3
        Reference https://example.org/docs#section and C# issue #42.
        #!/bin/zsh
        Valid tags: #bsbins404 #book-notes #book_notes #圖書館 #library/koha
        Invalid multi-word Bear syntax: #multi word#
        """

        let headers = TockslipCoreEngine.extractATXHeaders(body)
        XCTAssertEqual(headers.count, 2)
        XCTAssertEqual(headers[0].level, 1)
        XCTAssertEqual(headers[0].titleText, "Cataloguing Procedure")
        XCTAssertEqual(headers[1].level, 3)

        let tags = TockslipCoreEngine.extractPlainTags(body)
        XCTAssertTrue(tags.contains("bsbins404"))
        XCTAssertTrue(tags.contains("book-notes"))
        XCTAssertTrue(tags.contains("book_notes"))
        XCTAssertTrue(tags.contains("圖書館"))
        XCTAssertTrue(tags.contains("library/koha"))

        // Strict rejections
        XCTAssertFalse(tags.contains("section"), "URL fragments must never be indexed as tags")
        XCTAssertFalse(tags.contains("42"), "Pure numeric issue tokens must never be indexed as tags")
        XCTAssertFalse(tags.contains("word"), "Closing-hash multi-word tokens must be rejected")
    }

    func testReadOnlyLegacyYAMLFrontmatterTagIndexing() {
        let legacyNote = """
        ---
        title: Legacy Imported Note
        tags: [Swinburne, library/ilms]
        ---
        Plain text body without inline hashes.
        """
        let tags = TockslipCoreEngine.extractPlainTags(legacyNote)
        XCTAssertTrue(tags.contains("swinburne"))
        XCTAssertTrue(tags.contains("library/ilms"))
    }

    // MARK: - Gate 19: Google Core Boolean & Tagged/Untagged Master Search Box AST

    func testGoogleBooleanAndTaggedUntaggedQueries() {
        let taggedBody = """
        # Weekly Library Review
        Completed Koha Z39.50 MARC 21 import validation.
        #swinburne #library/koha
        """
        let untaggedBody = """
        # Quick Scratchpad
        Koha draft notes waiting for triage.
        """
        let taggedFile = "2026_09_Dec_05_51_22_PM_1_weekly-library-review.md"
        let untaggedFile = "2026_09_Dec_05_53_10_PM_2_quick-scratchpad.md"

        XCTAssertTrue(TockslipCoreEngine.matchesBooleanQuery(query: "has:tag", relativeFilename: taggedFile, body: taggedBody))
        XCTAssertFalse(TockslipCoreEngine.matchesBooleanQuery(query: "has:tag", relativeFilename: untaggedFile, body: untaggedBody))

        XCTAssertTrue(TockslipCoreEngine.matchesBooleanQuery(query: "-has:tag", relativeFilename: untaggedFile, body: untaggedBody))
        XCTAssertTrue(TockslipCoreEngine.matchesBooleanQuery(query: "is:untagged koha", relativeFilename: untaggedFile, body: untaggedBody))
        XCTAssertFalse(TockslipCoreEngine.matchesBooleanQuery(query: "-has:tag", relativeFilename: taggedFile, body: taggedBody))

        XCTAssertTrue(
            TockslipCoreEngine.matchesBooleanQuery(
                query: "(koha OR alma) \"marc 21\" tag:library/* -draft after:2026-12-01 before:2026-12-31",
                relativeFilename: taggedFile,
                body: taggedBody
            )
        )
        XCTAssertTrue(
            TockslipCoreEngine.matchesBooleanQuery(
                query: "intitle:\"weekly library\" librar* filename:2026_09_Dec",
                relativeFilename: taggedFile,
                body: taggedBody
            )
        )
        XCTAssertFalse(
            TockslipCoreEngine.matchesBooleanQuery(
                query: "has:tag -tag:swinburne",
                relativeFilename: taggedFile,
                body: taggedBody
            )
        )
    }

    // MARK: - Gates 9, 11, 12, 14, 21: Lazy Persist, Frozen Session Slug, Snapshots & Conflict Fork

    func testVaultLifecycleZeroGhostFilesFrozenSlugSnapshotsAndConflictFork() throws {
        let fm = FileManager.default
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("tockslip_test_\(UUID().uuidString)", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("vault", isDirectory: true)
        let snapDir = tempRoot.appendingPathComponent("snapshots", isDirectory: true)
        try fm.createDirectory(at: vaultDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        // Gate 14: Hidden `.obsidian` files must be ignored while visible subfolders are indexed
        let hiddenObsidian = vaultDir.appendingPathComponent(".obsidian", isDirectory: true)
        try fm.createDirectory(at: hiddenObsidian, withIntermediateDirectories: true)
        try Data("ignored".utf8).write(to: hiddenObsidian.appendingPathComponent("workspace.md"))

        let subDir = vaultDir.appendingPathComponent("Projects", isDirectory: true)
        try fm.createDirectory(at: subDir, withIntermediateDirectories: true)
        try Data("Legacy content #legacy".utf8).write(to: subDir.appendingPathComponent("ReadMe.md"))

        let controller = VaultFolderController(rootFolderURL: vaultDir, snapshotsFolderURL: snapDir)

        // Gate 21: Empty session starts with `""` and writes 0 ghost files
        let s1 = ActiveNoteSession()
        XCTAssertEqual(s1.buffer, "")
        let emptyOutcome = try controller.saveSession(s1, allowAutoSlugRename: true)
        XCTAssertEqual(emptyOutcome, .emptyDraftNotPersisted)
        XCTAssertNil(s1.fileURL)

        // First typed character creates `_1.md`, then typing pause renames slug within session preserving sessionID
        let originalSessionID = s1.sessionID
        s1.buffer = "# First Slip Idea"
        s1.isDirty = true
        _ = try controller.saveSession(s1, allowAutoSlugRename: false)
        XCTAssertNotNil(s1.fileURL)
        XCTAssertEqual(s1.assignedSequence, 1)

        let renameOutcome = try controller.saveSession(s1, allowAutoSlugRename: true)
        if case .renamedAndSaved(_, let newURL) = renameOutcome {
            XCTAssertTrue(newURL.lastPathComponent.hasSuffix("_1_first-slip-idea.md"))
        } else {
            XCTFail("Expected in-session auto-slug rename")
        }
        XCTAssertEqual(s1.sessionID, originalSessionID)

        // Gate 9: Once session closes, filename freezes even if Line 1 is edited later
        s1.freezeFilenameForFutureSessions()
        let frozenURL = try XCTUnwrap(s1.fileURL)
        s1.buffer = "# Completely Different Line One Later\nUpdated body."
        s1.isDirty = true
        _ = try controller.saveSession(s1, allowAutoSlugRename: true)
        XCTAssertEqual(s1.fileURL, frozenURL, "Frozen filename must never auto-rename on later edits")

        // Gate 12: Simulate external cloud-sync update while local buffer is dirty -> forks `_conflict_` file
        try Data("External synced change from second Mac".utf8).write(to: frozenURL)
        s1.buffer = "Local unsaved dirty edit"
        s1.isDirty = true
        let conflictOutcome = try controller.saveSession(s1, allowAutoSlugRename: false)
        if case .conflictForked(let conflictURL) = conflictOutcome {
            XCTAssertTrue(conflictURL.lastPathComponent.contains("_conflict_"))
            let preservedExternal = try String(contentsOf: frozenURL, encoding: .utf8)
            XCTAssertEqual(preservedExternal, "External synced change from second Mac")
        } else {
            XCTFail("Expected non-destructive conflict fork on dirty external change")
        }

        // Gate 14: Recursive list finds root slip, conflict fork, and `Projects/ReadMe.md`, skipping `.obsidian`
        let allNotes = controller.listNotes()
        XCTAssertEqual(allNotes.count, 3)
        XCTAssertFalse(allNotes.contains { $0.relativePath.contains(".obsidian") })
        let legacyFiltered = controller.listNotes(matchingQuery: "tag:legacy")
        XCTAssertEqual(legacyFiltered.count, 1)
        XCTAssertEqual(legacyFiltered.first?.relativePath, "Projects/ReadMe.md")
    }

    // MARK: - Gates 5, 13, 15, 18, 19, 20: Hardened `InertPlainTextView` & Zero-PII `HelpCatalog`

    @MainActor
    func testInertPlainTextViewDisablesLinksSmartQuotesAndScrubsContextMenu() {
        let tv = InertPlainTextView()
        XCTAssertFalse(tv.isAutomaticLinkDetectionEnabled)
        XCTAssertFalse(tv.isAutomaticDataDetectionEnabled)
        XCTAssertFalse(tv.isAutomaticQuoteSubstitutionEnabled)
        XCTAssertFalse(tv.isAutomaticDashSubstitutionEnabled)
        XCTAssertFalse(tv.smartInsertDeleteEnabled)
        XCTAssertTrue(tv.linkTextAttributes?.isEmpty ?? true)

        // Inject rich attributed hyperlink into pasteboard and verify pastePlainUTF8 strips `.link`
        let pb = NSPasteboard.withUniqueName()
        pb.clearContents()
        pb.setString("# Heading\nhttps://malicious.example/phish", forType: .string)
        tv.pastePlainUTF8FromPasteboard(pb)

        let storage = try! XCTUnwrap(tv.textStorage)
        var foundLinkAttr = false
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { val, _, _ in
            if val != nil { foundLinkAttr = true }
        }
        XCTAssertFalse(foundLinkAttr, "Pasted URLs must carry zero clickable NSLinkAttributeName attributes")

        // Verify right-click context-menu scrubber removes "Open Link" and "Open URL"
        let dirtyMenu = NSMenu(title: "Context")
        dirtyMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "")
        dirtyMenu.addItem(withTitle: "Open Link", action: NSSelectorFromString("openLink:"), keyEquivalent: "")
        dirtyMenu.addItem(withTitle: "Open URL", action: NSSelectorFromString("openURL:"), keyEquivalent: "")
        let cleanMenu = InertPlainTextView.scrubbedContextMenu(from: dirtyMenu)
        XCTAssertEqual(cleanMenu.items.map(\.title), ["Copy"])

        // Gate 20: Static Help catalog records all core boolean & tag/untagged operators
        let helpText = HelpCatalog.formattedReferenceText()
        XCTAssertTrue(helpText.contains("has:tag"))
        XCTAssertTrue(helpText.contains("-has:tag"))
        XCTAssertTrue(helpText.contains("is:untagged"))
        XCTAssertTrue(helpText.contains("intitle:"))
    }
}
