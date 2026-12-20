// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import Foundation
import XCTest
@testable import TockslipCore

final class VaultTagsIndexTests: XCTestCase {

    func testCollectAlphabeticalHashtagsDeduplicatesAndSortsAcrossNotesAndSubfolders() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-tags-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let subDir = tempDir.appendingPathComponent("Research", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        try "Note one #zebra and #Alpha and #koha".write(
            to: tempDir.appendingPathComponent("2026_20_Dec_07_00_00_AM_1_one.md"),
            atomically: true,
            encoding: .utf8
        )
        try "Note two #koha #beta/sub and #MARC21".write(
            to: subDir.appendingPathComponent("2026_20_Dec_07_01_00_AM_2_two.md"),
            atomically: true,
            encoding: .utf8
        )

        let controller = VaultFolderController(rootFolderURL: tempDir)
        let hashtags = VaultTagsIndex.collectAlphabeticalHashtags(in: controller)
        XCTAssertEqual(hashtags, ["#alpha", "#beta/sub", "#koha", "#marc21", "#zebra"])

        let rendered = VaultTagsIndex.formattedReadOnlyTagsText(hashtags: hashtags)
        XCTAssertTrue(rendered.contains("# Tags (A–Z)"))
        XCTAssertFalse(rendered.contains("Type any #hashtag below in plain text into the Search box in Tockslip to locate matching notes."))
        XCTAssertTrue(rendered.contains("#alpha\n#beta/sub\n#koha\n#marc21\n#zebra"))
    }

    func testFormattedReadOnlyTagsTextHandlesEmptyVaultCleanly() {
        let rendered = VaultTagsIndex.formattedReadOnlyTagsText(hashtags: [])
        XCTAssertFalse(rendered.contains("Type any #hashtag below in plain text into the Search box in Tockslip to locate matching notes."))
        XCTAssertTrue(rendered.contains("No #hashtags found"))
    }

    func testSaveTagsMarkdownWritesUTF8FileAndEnsuresMarkdownExtension() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tockslip-tags-save-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let filename = VaultTagsIndex.defaultExportFilename()
        XCTAssertTrue(filename.hasPrefix("Tockslip_Tags_"))
        XCTAssertTrue(filename.hasSuffix(".md"))

        let content = VaultTagsIndex.formattedReadOnlyTagsText(hashtags: ["#alpha", "#koha", "#zebra"])
        let noExtURL = tempDir.appendingPathComponent("exported-tags")
        let savedURL = try VaultTagsIndex.saveTagsMarkdown(content, to: noExtURL)
        XCTAssertEqual(savedURL.pathExtension, "md")
        XCTAssertEqual(try String(contentsOf: savedURL, encoding: .utf8), content)

        let explicitMdURL = tempDir.appendingPathComponent("custom-tags.md")
        let savedExplicit = try VaultTagsIndex.saveTagsMarkdown(content, to: explicitMdURL)
        XCTAssertEqual(savedExplicit, explicitMdURL)
        XCTAssertEqual(try String(contentsOf: savedExplicit, encoding: .utf8), content)
    }
}
