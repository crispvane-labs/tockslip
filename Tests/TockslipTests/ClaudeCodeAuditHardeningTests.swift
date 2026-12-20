// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

/// Tests for the APIs and guards added by the v0.5.5 independent audit.
final class ClaudeCodeAuditHardeningTests: XCTestCase {

    private func makeTempDir(_ label: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-audit-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // TockslipTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    // MARK: - Move: partial failure reporting

    func testMoveReportKeepsCompletedMovesAndListsEveryFailure() throws {
        let fm = FileManager.default
        let root = try makeTempDir("report")
        defer { try? fm.removeItem(at: root) }
        let vault = root.appendingPathComponent("Vault", isDirectory: true)
        let sub = vault.appendingPathComponent("Sub", isDirectory: true)
        let dest = root.appendingPathComponent("Archive", isDirectory: true)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)

        let first = vault.appendingPathComponent("a.md")
        let second = sub.appendingPathComponent("a.md")
        let outside = root.appendingPathComponent("outside.md")
        let folderNamedLikeNote = vault.appendingPathComponent("folder.md", isDirectory: true)
        try "one".write(to: first, atomically: true, encoding: .utf8)
        try "two".write(to: second, atomically: true, encoding: .utf8)
        try "three".write(to: outside, atomically: true, encoding: .utf8)
        try fm.createDirectory(at: folderNamedLikeNote, withIntermediateDirectories: true)
        try "kept".write(to: dest.appendingPathComponent("a.md"), atomically: true, encoding: .utf8)

        let controller = VaultFolderController(rootFolderURL: vault)
        let report = try controller.moveNotesReportingFailures(
            [first, outside, first, folderNamedLikeNote, second, vault.appendingPathComponent("missing.md")],
            toDestinationDirectory: dest
        )

        // Two real notes moved under distinct collision-safe names; the pre-existing file is intact.
        XCTAssertEqual(report.moved.map(\.destinationURL.lastPathComponent), ["a_1.md", "a_2.md"])
        XCTAssertEqual(try String(contentsOf: dest.appendingPathComponent("a.md"), encoding: .utf8), "kept")
        XCTAssertEqual(try String(contentsOf: dest.appendingPathComponent("a_1.md"), encoding: .utf8), "one")
        XCTAssertEqual(try String(contentsOf: dest.appendingPathComponent("a_2.md"), encoding: .utf8), "two")

        // The out-of-vault file and the folder are reported, not moved; the missing path is skipped.
        XCTAssertEqual(
            Set(report.failures.map(\.sourceURL.lastPathComponent)),
            ["outside.md", "folder.md"]
        )
        XCTAssertTrue(fm.fileExists(atPath: outside.path))
        XCTAssertTrue(fm.fileExists(atPath: folderNamedLikeNote.path))
    }

    func testMoveIntoTheNotesOwnFolderIsANoOpEvenThroughASymlinkedPath() throws {
        let fm = FileManager.default
        let root = try makeTempDir("same-dir")
        defer { try? fm.removeItem(at: root) }
        let vault = root.appendingPathComponent("Vault", isDirectory: true)
        try fm.createDirectory(at: vault, withIntermediateDirectories: true)
        let alias = root.appendingPathComponent("VaultAlias")
        try fm.createSymbolicLink(at: alias, withDestinationURL: vault)
        let note = vault.appendingPathComponent("n.md")
        try "same".write(to: note, atomically: true, encoding: .utf8)

        let controller = VaultFolderController(rootFolderURL: vault)
        let report = try controller.moveNotesReportingFailures([note], toDestinationDirectory: alias)
        XCTAssertTrue(report.moved.isEmpty)
        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: vault.path), ["n.md"], "No `n_1.md` duplicate may appear")
    }

    // MARK: - Read-only text views

    @MainActor
    func testPasteIsIgnoredByReadOnlyViewsAndStillWorksInTheEditor() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("tockslip-audit-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("pasted\r\ntext", forType: .string)

        let readOnly = InertPlainTextView()
        readOnly.string = "# Tags (A–Z)"
        readOnly.isEditable = false
        readOnly.pastePlainUTF8FromPasteboard(pasteboard)
        XCTAssertEqual(readOnly.string, "# Tags (A–Z)")

        let editor = InertPlainTextView()
        editor.string = ""
        editor.pastePlainUTF8FromPasteboard(pasteboard)
        XCTAssertEqual(editor.string, "pasted\ntext")
    }

    // MARK: - Line-number gutter alignment

    @MainActor
    func testGutterLabelBaselineMatchesEditorBaselineForBodyAndHeaderLines() throws {
        let view = InertPlainTextView()
        view.setFrameSize(NSSize(width: 480, height: 400))
        view.string = "body line\n# Header line\nlast"
        view.applyTwoPrimitiveStyling()
        let layout = try XCTUnwrap(view.layoutManager)
        let container = try XCTUnwrap(view.textContainer)
        layout.ensureLayout(for: container)

        let gutterFont = NSFont.monospacedDigitSystemFont(ofSize: max(10, view.currentBodyFontSize - 2), weight: .regular)
        let labelHeight = ("8" as NSString).size(withAttributes: [.font: gutterFont]).height

        for lineStart in LineNumberCalculator.lineStartOffsets(for: view.string) {
            let glyph = layout.glyphIndexForCharacter(at: lineStart)
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let baseline = layout.location(forGlyphAt: glyph).y
            XCTAssertGreaterThan(baseline, 0)

            let originY = LineNumberGutterLayout.labelOriginY(
                fragmentMinY: fragment.minY,
                fragmentHeight: fragment.height,
                baselineOffsetInFragment: baseline,
                labelAscender: gutterFont.ascender,
                labelHeight: labelHeight
            )
            XCTAssertEqual(originY + gutterFont.ascender, fragment.minY + baseline, accuracy: 0.01)

            // The previous rule (centre the label in the fragment) put the number's baseline
            // visibly above the text baseline because of the 1.6x line-height multiple.
            let centredBaseline = fragment.minY + max(0, (fragment.height - labelHeight) / 2) + gutterFont.ascender
            XCTAssertGreaterThan((fragment.minY + baseline) - centredBaseline, 2.0)
        }
    }

    func testGutterLayoutFallsBackToCentringWithoutABaseline() {
        XCTAssertEqual(
            LineNumberGutterLayout.labelOriginY(
                fragmentMinY: 100, fragmentHeight: 30, baselineOffsetInFragment: nil,
                labelAscender: 12, labelHeight: 16
            ),
            107
        )
        XCTAssertEqual(
            LineNumberGutterLayout.labelOriginY(
                fragmentMinY: 100, fragmentHeight: 30, baselineOffsetInFragment: 500,
                labelAscender: 12, labelHeight: 16
            ),
            107,
            "An out-of-range baseline is ignored"
        )
        XCTAssertEqual(
            LineNumberGutterLayout.estimatedBaselineOffset(fragmentHeight: 32, bodyFontDescender: -4, paragraphSpacing: 4),
            24
        )
        XCTAssertNil(LineNumberGutterLayout.estimatedBaselineOffset(fragmentHeight: 0, bodyFontDescender: -4, paragraphSpacing: 4))
    }

    // MARK: - Folder watcher: no descriptor leak on a lost start/stop race

    func testDiscardingANeverActivatedSourceStillRunsItsCancelHandler() throws {
        let dir = try makeTempDir("watch")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fd = open(dir.path, O_EVTONLY)
        XCTAssertGreaterThanOrEqual(fd, 0)

        let closed = expectation(description: "cancel handler closes the descriptor")
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write], queue: DispatchQueue(label: "tockslip.audit.watch")
        )
        source.setEventHandler {}
        source.setCancelHandler {
            close(fd)
            closed.fulfill()
        }
        VaultDirectoryWatcher.discardNeverActivated(source)
        wait(for: [closed], timeout: 5)
        XCTAssertEqual(fcntl(fd, F_GETFD), -1, "The descriptor must be closed")
    }

    // MARK: - Pinned store: safe under concurrent access

    func testPinnedStoreSurvivesConcurrentReadsAndWrites() throws {
        let suite = "org.crispvane.tockslip.audit.pins.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PinnedNotesStore(defaults: defaults, storageKey: "pins")
        let vault = URL(fileURLWithPath: "/vault-\(UUID().uuidString)", isDirectory: true)

        DispatchQueue.concurrentPerform(iterations: 400) { i in
            let path = "note-\(i % 20).md"
            switch i % 4 {
            case 0: store.pin(relativePath: path, inVaultRoot: vault)
            case 1: _ = store.isPinned(relativePath: path, inVaultRoot: vault)
            case 2: _ = store.pinnedPaths(inVaultRoot: vault)
            default: store.unpin(relativePath: path, inVaultRoot: vault)
            }
        }
        store.pinMany(relativePaths: ["final.md"], inVaultRoot: vault)
        let reloaded = PinnedNotesStore(defaults: defaults, storageKey: "pins")
        XCTAssertTrue(reloaded.isPinned(relativePath: "final.md", inVaultRoot: vault))
    }

    // MARK: - Release metadata and policy gates

    func testEntitlementsAreExactlyTheMinimalZeroNetworkAllowlist() throws {
        let url = Self.repoRoot.appendingPathComponent("macos/App.entitlements")
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        )
        XCTAssertEqual(
            Set(plist.keys),
            [
                "com.apple.security.app-sandbox",
                "com.apple.security.files.bookmarks.app-scope",
                "com.apple.security.files.user-selected.read-write"
            ]
        )
        for (key, value) in plist {
            XCTAssertEqual(value as? Bool, true, "\(key) must be true")
        }
    }

    func testInfoPlistCarriesARealReleaseVersion() throws {
        let url = Self.repoRoot.appendingPathComponent("macos/Info.plist")
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        )
        let short = try XCTUnwrap(plist["CFBundleShortVersionString"] as? String)
        let build = try XCTUnwrap(plist["CFBundleVersion"] as? String)
        let pattern = #"^[0-9]+(\.[0-9]+){0,2}$"#
        XCTAssertNotNil(short.range(of: pattern, options: .regularExpression))
        XCTAssertNotNil(build.range(of: pattern, options: .regularExpression))
        XCTAssertNotEqual(short, "0.1.0", "The placeholder version must not ship in a later release")
    }

    /// `pre-commit --all` used to list files with `git ls-files` only; outside a Git work tree
    /// (an exported source archive, a CI tarball) that lists nothing and the gate reported success
    /// without reading a single file.
    func testZeroPIIGateScansTheTreeAndFailsOnALeakEvenOutsideGit() throws {
        let fm = FileManager.default
        let python = URL(fileURLWithPath: "/usr/bin/python3")
        let hook = Self.repoRoot.appendingPathComponent(".githooks/pre-commit")
        guard fm.isExecutableFile(atPath: python.path), fm.fileExists(atPath: hook.path) else {
            throw XCTSkip("python3 or the hook is not available in this environment")
        }
        let root = try makeTempDir("gate")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent(".githooks"), withIntermediateDirectories: true)
        try fm.copyItem(at: hook, to: root.appendingPathComponent(".githooks/pre-commit"))
        try fm.createDirectory(at: root.appendingPathComponent("dist"), withIntermediateDirectories: true)

        func runGate() throws -> (status: Int32, output: String) {
            let process = Process()
            process.executableURL = python
            process.arguments = ["-I", root.appendingPathComponent(".githooks/pre-commit").path, "--all"]
            process.currentDirectoryURL = root
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }

        try "clean file\n".write(to: root.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        let clean = try runGate()
        XCTAssertEqual(clean.status, 0, clean.output)
        XCTAssertTrue(clean.output.contains("PASS ("), clean.output)

        // Assembled at run time so this test file itself never contains a home-directory path.
        let leak = "built at " + "/" + "Users" + "/" + "someone" + "/project\n"
        try leak.write(to: root.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        let dirty = try runGate()
        XCTAssertEqual(dirty.status, 1, dirty.output)
        XCTAssertTrue(dirty.output.contains("notes.txt"), dirty.output)

        // Build output directories are not source and are not scanned.
        try fm.moveItem(at: root.appendingPathComponent("notes.txt"), to: root.appendingPathComponent("dist/notes.txt"))
        XCTAssertEqual(try runGate().status, 0)
    }
}
