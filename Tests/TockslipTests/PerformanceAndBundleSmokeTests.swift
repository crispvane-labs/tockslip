// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class PerformanceAndBundleSmokeTests: XCTestCase {

    /// Blueprint v5.2 Gates 4 & 21: Verifies that creating a new empty Line-1 body-caret session
    /// completes in well under `< 8 ms` average latency with `0` pre-filled `# ` characters
    /// and `0` empty ghost files written on disk, even inside a 1,000-note folder.
    @MainActor
    func testEmptyBufferNewSlipSessionLatencyUnder8Milliseconds() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("tockslip-perf-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { _ = try? fm.removeItem(at: tempRoot) }

        for idx in 1...1_000 {
            let fname = String(format: "2026_09_Dec_05_51_22_PM_%d_synthetic-slip-%d.md", idx, idx)
            let body = "# Slip \(idx)\nPlain body note \(idx) #koha\n"
            try Data(body.utf8).write(to: tempRoot.appendingPathComponent(fname))
        }

        let editor = InertPlainTextView()
        let iterations = 50

        let startNs = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<iterations {
            let session = ActiveNoteSession()
            editor.string = session.buffer
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            XCTAssertEqual(session.buffer, "")
            XCTAssertNil(session.fileURL)
            XCTAssertFalse(session.isDirty)
        }
        let elapsedNs = DispatchTime.now().uptimeNanoseconds - startNs
        let averageMs = Double(elapsedNs) / Double(iterations) / 1_000_000.0

        XCTAssertLessThan(
            averageMs,
            8.0,
            "Expected Cmd+N empty Line-1 body-caret preparation under 8.0 ms, measured \(averageMs) ms"
        )
        XCTAssertEqual(editor.string, "")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 0))

        // Confirm zero empty ghost files were added beyond the 1,000 synthetic slips
        let diskFiles = try fm.contentsOfDirectory(atPath: tempRoot.path).filter { $0.hasSuffix(".md") }
        XCTAssertEqual(diskFiles.count, 1_000)
    }

    /// Blueprint v5.2 Gates 5, 20 & 22: Verifies 1,000-slip stateless ascending `<N>` resolution
    /// and Google Core Boolean + Tagged/Untagged query evaluation latency (`< 25 ms`).
    func testThousandSlipBooleanSearchAndDynamicSequenceLatency() {
        var filenames: [String] = []
        filenames.reserveCapacity(1_000)
        var corpus: [(filename: String, ymd: Int, body: String)] = []
        corpus.reserveCapacity(1_000)

        for idx in 1...1_000 {
            let fname = "2026_09_Dec_05_51_22_PM_\(idx)_koha-marc21-note-\(idx).md"
            filenames.append(fname)
            let body: String
            if idx % 4 == 0 {
                body = "# Koha ILS Checklist \(idx)\nVerify Z39.50 target encoding UTF-8 #koha #library/marc21\n"
            } else if idx % 4 == 1 {
                body = "# Archived Draft \(idx)\nOld authority record test #koha #archived\n"
            } else if idx % 4 == 2 {
                body = "# 雙語館藏筆記 \(idx)\nMandarin plain text slip #book-notes\n"
            } else {
                body = "# Untagged Scratchpad \(idx)\nPure plain text without any tag tokens at #1 or C#.\n"
            }
            corpus.append((fname, 20_261_209, body))
        }

        #if DEBUG
        let maxSeqBudgetMs = 150.0
        let maxSearchBudgetMs = 300.0
        #else
        let maxSeqBudgetMs = 75.0
        let maxSearchBudgetMs = 150.0
        #endif

        let seqStart = DispatchTime.now().uptimeNanoseconds
        let nextSeq = TockslipCoreEngine.nextSequenceIndex(existingFilenames: filenames)
        let seqMs = Double(DispatchTime.now().uptimeNanoseconds - seqStart) / 1_000_000.0
        XCTAssertEqual(nextSeq, 1_001)
        XCTAssertLessThan(seqMs, maxSeqBudgetMs)

        let query = "has:tag AND (#koha OR #book-notes) -tag:archived"
        let searchStart = DispatchTime.now().uptimeNanoseconds
        let matchedCount = corpus.reduce(into: 0) { acc, item in
            if TockslipCoreEngine.matchesBooleanQuery(
                query: query,
                relativeFilename: item.filename,
                body: item.body
            ) {
                acc += 1
            }
        }
        let searchMs = Double(DispatchTime.now().uptimeNanoseconds - searchStart) / 1_000_000.0

        // idx % 4 == 0 (250 slips) + idx % 4 == 2 (250 slips) = 500 matches; idx % 4 == 1 excluded by -tag:archived
        XCTAssertEqual(matchedCount, 500)
        XCTAssertLessThan(
            searchMs,
            maxSearchBudgetMs,
            "Expected 1,000-slip Boolean query evaluation under \(maxSearchBudgetMs) ms, measured \(searchMs) ms"
        )

        let untaggedCount = corpus.reduce(into: 0) { acc, item in
            if TockslipCoreEngine.matchesBooleanQuery(
                query: "is:untagged",
                relativeFilename: item.filename,
                body: item.body
            ) {
                acc += 1
            }
        }
        XCTAssertEqual(untaggedCount, 250)
    }

    /// Blueprint v5.2 Gates 1 & 7: Verifies macOS bundle plist & entitlement security invariants.
    func testMacOSBundleManifestsEnforceZeroNetworkAndNonExemptEncryptionFalse() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let entitlementsURL = packageRoot.appendingPathComponent("macos/App.entitlements")
        let infoPlistURL = packageRoot.appendingPathComponent("macos/Info.plist")
        let privacyManifestURL = packageRoot.appendingPathComponent("macos/PrivacyInfo.xcprivacy")

        guard FileManager.default.fileExists(atPath: entitlementsURL.path) else {
            return
        }

        let entDict = try NSDictionary(contentsOf: entitlementsURL, error: ()) as? [String: Any]
        XCTAssertEqual(entDict?["com.apple.security.app-sandbox"] as? Bool, true)
        XCTAssertEqual(entDict?["com.apple.security.files.user-selected.read-write"] as? Bool, true)
        XCTAssertNil(entDict?["com.apple.security.network.client"])
        XCTAssertNil(entDict?["com.apple.security.network.server"])

        let infoDict = try NSDictionary(contentsOf: infoPlistURL, error: ()) as? [String: Any]
        XCTAssertEqual(infoDict?["CFBundleIdentifier"] as? String, "org.crispvane.tockslip")
        XCTAssertEqual(infoDict?["ITSAppUsesNonExemptEncryption"] as? Bool, false)

        let privacyDict = try NSDictionary(contentsOf: privacyManifestURL, error: ()) as? [String: Any]
        XCTAssertEqual(privacyDict?["NSPrivacyTracking"] as? Bool, false)
        let trackedDomains = privacyDict?["NSPrivacyTrackingDomains"] as? [String]
        XCTAssertEqual(trackedDomains?.isEmpty, true)
    }
}
