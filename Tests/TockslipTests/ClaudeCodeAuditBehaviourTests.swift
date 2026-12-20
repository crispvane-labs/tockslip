// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

/// Regression tests for defects found in the v0.5.5 independent audit. Every test in this file
/// uses only API that existed before the audit, so each one fails against the pre-audit sources.
final class ClaudeCodeAuditBehaviourTests: XCTestCase {

    private func makeTempDir(_ label: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-audit-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Data safety: auto-slug rename

    /// The dirty-session auto-slug rename trusted the directory listing alone. Anything on disk
    /// that the listing does not report (here a folder; in the field an undownloaded cloud
    /// placeholder or a file a sync client created a moment ago) was written over.
    func testDirtyAutoSlugRenameNeverWritesOverAnExistingItemMissingFromTheListing() throws {
        let fm = FileManager.default
        let root = try makeTempDir("slug")
        defer { try? fm.removeItem(at: root) }
        let vault = root.appendingPathComponent("Vault", isDirectory: true)
        let snaps = root.appendingPathComponent("Snaps", isDirectory: true)
        try fm.createDirectory(at: vault, withIntermediateDirectories: true)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let created = Date(timeIntervalSince1970: 1_797_000_000)
        let controller = VaultFolderController(rootFolderURL: vault, snapshotsFolderURL: snaps, calendar: calendar)

        let session = ActiveNoteSession(creationDate: created)
        session.buffer = "Quarterly plan\nbody"
        session.isDirty = true
        guard case .saved(let firstURL) = try controller.saveSession(session, allowAutoSlugRename: false) else {
            return XCTFail("First save should create the slip")
        }
        let sequence = try XCTUnwrap(session.assignedSequence)

        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: created)
        let desiredName = TockslipCoreEngine.formatSlipFilename(
            year: comps.year ?? 0, month: comps.month ?? 0, day: comps.day ?? 0,
            hour24: comps.hour ?? 0, minute: comps.minute ?? 0, second: comps.second ?? 0,
            sequence: sequence, rawLine1: session.buffer
        )
        XCTAssertNotEqual(desiredName, firstURL.lastPathComponent)

        // Occupy the auto-slug target with something the notes listing does not report.
        let occupied = vault.appendingPathComponent(desiredName, isDirectory: true)
        try fm.createDirectory(at: occupied, withIntermediateDirectories: true)
        let sentinel = occupied.appendingPathComponent("keep.txt")
        try "do not lose me".write(to: sentinel, atomically: true, encoding: .utf8)

        session.buffer = "Quarterly plan\nbody edited"
        session.isDirty = true
        let outcome = try controller.saveSession(session, allowAutoSlugRename: true)

        XCTAssertEqual(outcome, .saved(firstURL), "Save must stay in place when the slug name is taken")
        XCTAssertEqual(try String(contentsOf: firstURL, encoding: .utf8), "Quarterly plan\nbody edited")
        XCTAssertEqual(try String(contentsOf: sentinel, encoding: .utf8), "do not lose me")
        XCTAssertFalse(session.isDirty)
    }

    // MARK: - Data safety: Move

    func testMoveNotesRefusesFilesOutsideTheVaultAndLeavesThemUntouched() throws {
        let fm = FileManager.default
        let root = try makeTempDir("move-outside")
        defer { try? fm.removeItem(at: root) }
        let vault = root.appendingPathComponent("Vault", isDirectory: true)
        let dest = root.appendingPathComponent("Archive", isDirectory: true)
        let elsewhere = root.appendingPathComponent("Elsewhere", isDirectory: true)
        for dir in [vault, dest, elsewhere] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let outside = elsewhere.appendingPathComponent("private.md")
        try "not a vault note".write(to: outside, atomically: true, encoding: .utf8)
        let inside = vault.appendingPathComponent("note.md")
        try "vault note".write(to: inside, atomically: true, encoding: .utf8)

        let controller = VaultFolderController(rootFolderURL: vault)

        // A batch that mixes a real note with an out-of-vault path moves only the real note.
        let outcomes = try controller.moveNotes([inside, outside], toDestinationDirectory: dest)
        XCTAssertEqual(outcomes.map(\.sourceURL.lastPathComponent), ["note.md"])
        XCTAssertTrue(fm.fileExists(atPath: outside.path), "A file outside the vault must never be moved")
        XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent("private.md").path))

        // A batch with nothing movable reports the refusal instead of silently succeeding.
        XCTAssertThrowsError(try controller.moveNotes([outside], toDestinationDirectory: dest))
        XCTAssertTrue(fm.fileExists(atPath: outside.path))
    }

    func testMoveNotesRefusesSymlinkInsideVaultPointingOutside() throws {
        let fm = FileManager.default
        let root = try makeTempDir("move-symlink")
        defer { try? fm.removeItem(at: root) }
        let vault = root.appendingPathComponent("Vault", isDirectory: true)
        let dest = root.appendingPathComponent("Archive", isDirectory: true)
        try fm.createDirectory(at: vault, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let secret = root.appendingPathComponent("secret.md")
        try "outside".write(to: secret, atomically: true, encoding: .utf8)
        let link = vault.appendingPathComponent("link.md")
        try fm.createSymbolicLink(at: link, withDestinationURL: secret)

        let controller = VaultFolderController(rootFolderURL: vault)
        XCTAssertThrowsError(try controller.moveNotes([link], toDestinationDirectory: dest))
        XCTAssertTrue(fm.fileExists(atPath: secret.path))
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link.path), "The link itself must stay in place")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dest.path), [])
    }

    // MARK: - Data safety: Tags export

    func testSaveTagsMarkdownNeverReplacesAFileAtAPathTheUserDidNotConfirm() throws {
        let fm = FileManager.default
        let dir = try makeTempDir("tags")
        defer { try? fm.removeItem(at: dir) }

        let existing = dir.appendingPathComponent("tags.md")
        try "my own note".write(to: existing, atomically: true, encoding: .utf8)

        // The user confirmed "tags" (no extension); "tags.md" was never shown in a Replace prompt.
        let confirmed = dir.appendingPathComponent("tags")
        XCTAssertThrowsError(try VaultTagsIndex.saveTagsMarkdown("# Tags (A–Z)\n\n#alpha", to: confirmed))
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "my own note")

        // An explicitly confirmed `.md` destination is still replaced, as the save panel promised.
        let saved = try VaultTagsIndex.saveTagsMarkdown("# Tags (A–Z)\n\n#alpha", to: existing)
        XCTAssertEqual(saved, existing)
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "# Tags (A–Z)\n\n#alpha")
    }

    // MARK: - Hide Markdown Syntax: literal text must stay visible

    private func hiddenSlices(_ text: String) -> [String] {
        let ns = text as NSString
        return MarkdownSyntaxHider.analyze(text: text).hiddenDelimiterRanges.map { ns.substring(with: $0) }
    }

    func testHideMarkdownSyntaxLeavesArithmeticAndSpacedDelimitersVisible() {
        XCTAssertEqual(hiddenSlices("area = 2 * 3 * 4"), [])
        XCTAssertEqual(hiddenSlices("a ** b ** c"), [])
        XCTAssertEqual(hiddenSlices("x _ y _ z"), [])
        XCTAssertEqual(hiddenSlices("left ~~ right ~~ end"), [])
        XCTAssertEqual(hiddenSlices("* bullet one * still the same bullet"), [])

        // Real emphasis is still recognised.
        XCTAssertEqual(hiddenSlices("a **bold** b"), ["**", "**"])
        XCTAssertEqual(hiddenSlices("an *italic* word"), ["*", "*"])
        XCTAssertEqual(hiddenSlices("a ~~gone~~ word"), ["~~", "~~"])
    }

    func testHideMarkdownSyntaxNeverHidesCharactersInsideCode() {
        // Inline code: only the two backticks are hidden, never the operators inside.
        XCTAssertEqual(hiddenSlices("run `a *b* c` now"), ["`", "`"])
        XCTAssertEqual(hiddenSlices("call `__init__` here"), ["`", "`"])
        XCTAssertEqual(hiddenSlices("see `[x](y)` literally"), ["`", "`"])

        // Fenced code: nothing is hidden, including the `# ` of a shell comment.
        let fenced = "```sh\n# install deps\necho **not bold** > out_file_\n```\n"
        XCTAssertEqual(hiddenSlices(fenced), [])
        let unclosed = "~~~\n# still code\n*x*\n"
        XCTAssertEqual(hiddenSlices(unclosed), [])

        // Markdown after a closed fence is recognised again.
        XCTAssertEqual(hiddenSlices("```\n# code\n```\n# Title\n"), ["# "])
    }

    @MainActor
    func testHideMarkdownSyntaxKeepsEveryUTF8ByteForMultilingualAndCodeHeavyText() {
        let raw = "# 見出し\n```\n# コメント **x**\n```\n2 * 3 * 4 と **太字** と `a_b_c`\r\nzażółć gęślą 🙂 e\u{301}\n"
        let view = InertPlainTextView()
        view.setFrameSize(NSSize(width: 400, height: 300))
        view.string = raw
        view.hideMarkdownSyntax = true
        view.applyTwoPrimitiveStyling()
        XCTAssertEqual(Array(view.string.utf8), Array(raw.utf8))
        view.hideMarkdownSyntax = false
        view.applyTwoPrimitiveStyling()
        XCTAssertEqual(Array(view.string.utf8), Array(raw.utf8))
    }

    // MARK: - Line numbers

    func testLineCountTreatsEveryUnicodeLineTerminatorAsOpeningANewLastLine() {
        XCTAssertEqual(LineNumberCalculator.lineCount(for: "A\u{2028}"), 2)
        XCTAssertEqual(LineNumberCalculator.lineCount(for: "A\u{2029}"), 2)
        XCTAssertEqual(LineNumberCalculator.lineCount(for: "A\u{0085}"), 2)
        XCTAssertEqual(LineNumberCalculator.lineStartOffsets(for: "A\u{2028}B\u{2029}"), [0, 2, 4])
        XCTAssertEqual(LineNumberCalculator.lineCount(for: "A\u{2028}B"), 2)
    }
}
