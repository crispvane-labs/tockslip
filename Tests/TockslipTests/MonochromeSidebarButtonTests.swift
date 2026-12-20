// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import XCTest
@testable import TockslipCore

final class MonochromeSidebarButtonTests: XCTestCase {

    @MainActor
    func testMonochromeButtonUsesFourRoundedCornersAndHighContrastLightDarkColors() throws {
        let button = TockslipMonochromeButton(title: "Create New Note", target: nil, action: nil)
        XCTAssertEqual(button.layer?.cornerRadius, 8.0)

        // Light Mode: pure black background, pure white foreground text
        button.applyMonochromeStyle(isDark: false)
        XCTAssertEqual(button.layer?.backgroundColor, NSColor.black.cgColor)
        let lightFg = button.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(lightFg, NSColor.white)
        XCTAssertEqual(button.attributedTitle.string, "Create New Note")

        // Dark Mode: pure white background, pure black foreground text
        button.applyMonochromeStyle(isDark: true)
        XCTAssertEqual(button.layer?.backgroundColor, NSColor.white.cgColor)
        let darkFg = button.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(darkFg, NSColor.black)
        XCTAssertEqual(button.attributedTitle.string, "Create New Note")
    }

    @MainActor
    func testActiveAndClickedTickPrefixNeverDuplicates() {
        let button = TockslipMonochromeButton(title: "Create New Note", target: nil, action: nil)
        XCTAssertEqual(button.displayedTitle, "Create New Note")

        button.setTickActive(true)
        XCTAssertEqual(button.displayedTitle, "✓ Create New Note")
        XCTAssertEqual(button.attributedTitle.string, "✓ Create New Note")

        // Calling again never duplicates the tick symbol
        button.setTickActive(true)
        XCTAssertEqual(button.displayedTitle, "✓ Create New Note")

        // Static formatter guards pre-ticked titles as well
        XCTAssertEqual(
            TockslipMonochromeButton.formattedTitle(baseTitle: "✓ Create New Note", isActive: true),
            "✓ Create New Note"
        )

        button.setTickActive(false)
        XCTAssertEqual(button.displayedTitle, "Create New Note")
    }

    @MainActor
    func testFoldersButtonMatchesMonochromeRoundedAndTickContract() {
        let foldersButton = TockslipMonochromeButton(title: "Folders", target: nil, action: nil)
        XCTAssertEqual(foldersButton.layer?.cornerRadius, 8.0)
        XCTAssertEqual(foldersButton.displayedTitle, "Folders")

        foldersButton.applyMonochromeStyle(isDark: false)
        XCTAssertEqual(foldersButton.layer?.backgroundColor, NSColor.black.cgColor)
        foldersButton.setTickActive(true)
        XCTAssertEqual(foldersButton.displayedTitle, "✓ Folders")

        foldersButton.applyMonochromeStyle(isDark: true)
        XCTAssertEqual(foldersButton.layer?.backgroundColor, NSColor.white.cgColor)
        foldersButton.setTickActive(false)
        XCTAssertEqual(foldersButton.displayedTitle, "Folders")
    }

    @MainActor
    func testSwitchingActiveTickBetweenPinnedAndTagsButtons() {
        let pinnedButton = TockslipMonochromeButton(title: "Pinned", target: nil, action: nil)
        let tagsButton = TockslipMonochromeButton(title: "Tags", target: nil, action: nil)

        // Activate Pinned -> ✓ Pinned, Tags unticked
        pinnedButton.setTickActive(true)
        tagsButton.setTickActive(false)
        XCTAssertEqual(pinnedButton.displayedTitle, "✓ Pinned")
        XCTAssertEqual(tagsButton.displayedTitle, "Tags")

        // Click Tags -> Pinned unticked, ✓ Tags stays active while Tags window is open
        pinnedButton.setTickActive(false)
        tagsButton.setTickActive(true)
        XCTAssertEqual(pinnedButton.displayedTitle, "Pinned")
        XCTAssertEqual(tagsButton.displayedTitle, "✓ Tags")

        // Close Tags window -> Tags unticked cleanly
        tagsButton.setTickActive(false)
        XCTAssertEqual(tagsButton.displayedTitle, "Tags")
    }
}
