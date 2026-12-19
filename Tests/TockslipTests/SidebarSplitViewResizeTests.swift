// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class SidebarSplitViewResizeTests: XCTestCase {

    /// Regression test reproducing the exact Auto Layout layout tree of `TockslipMain.buildMainWindow()`
    /// (including `NSSearchField`, `NSTableView` with 98-byte filenames, and an empty `""` `conflictBannerLabel`
    /// inside an `NSWindow` of size `1040 x 680`) and verifying that:
    /// 1. Initial launch places the left sidebar at `300 pt` and the editor at `~739 pt` (never hugging the editor to `48 pt`).
    /// 2. The right ledge of the sidebar resizes smoothly across `220 pt`..`644 pt` (`setSidebarWidth` & `setPosition`).
    /// 3. Extreme drag coordinates clamp safely at `>= 220 pt` sidebar minimum and `>= 340 pt` editor minimum.
    /// 4. `effectiveRect` exposes a generous `12 pt` wide interactive grab zone at the right ledge.
    /// 5. `toggleLeadingSidebar()` and `resetSidebarWidth()` collapse and restore `300 pt` deterministically.
    @MainActor
    func testSidebarRightLedgeResizesFreelyWithoutEmptyBannerHuggingOrCompressionLock() {
        let initialRect = NSRect(x: 0, y: 0, width: 1040, height: 680)
        let window = NSWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )

        let splitView = TockslipResizableSplitView(
            frame: initialRect,
            minimumLeadingWidth: 220,
            minimumTrailingWidth: 340,
            maximumLeadingFraction: 0.62,
            defaultLeadingWidth: 300,
            interactiveGrabThickness: 12
        )
        splitView.autoresizingMask = [.width, .height]

        let sidebarContainer = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 680))
        let searchField = NSSearchField()
        searchField.stringValue = "has:tag AND (#koha OR #book-notes) -tag:archived intitle:\"very long search string\""
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        searchField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)

        let tableView = NSTableView()
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SlipColumn"))
        col.minWidth = 120
        col.width = 276
        col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col)

        let tableScroll = NSScrollView()
        tableScroll.documentView = tableView
        tableScroll.hasVerticalScroller = true
        tableScroll.translatesAutoresizingMaskIntoConstraints = false

        sidebarContainer.addSubview(searchField)
        sidebarContainer.addSubview(tableScroll)
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: sidebarContainer.topAnchor, constant: 12),
            searchField.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 12),
            searchField.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -12),
            tableScroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            tableScroll.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
            tableScroll.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -6),
            tableScroll.bottomAnchor.constraint(equalTo: sidebarContainer.bottomAnchor)
        ])

        let editorContainer = NSView(frame: NSRect(x: 0, y: 0, width: 739, height: 680))
        let conflictBanner = NSTextField(labelWithString: "")
        conflictBanner.isHidden = true
        conflictBanner.translatesAutoresizingMaskIntoConstraints = false
        conflictBanner.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        conflictBanner.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)

        let editorView = InertPlainTextView()
        let editorScroll = NSScrollView()
        editorScroll.documentView = editorView
        editorScroll.translatesAutoresizingMaskIntoConstraints = false

        editorContainer.addSubview(conflictBanner)
        editorContainer.addSubview(editorScroll)
        NSLayoutConstraint.activate([
            conflictBanner.topAnchor.constraint(equalTo: editorContainer.topAnchor, constant: 6),
            conflictBanner.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor, constant: 24),
            conflictBanner.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor, constant: -24),
            editorScroll.topAnchor.constraint(equalTo: conflictBanner.bottomAnchor, constant: 4),
            editorScroll.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            editorScroll.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor),
            editorScroll.bottomAnchor.constraint(equalTo: editorContainer.bottomAnchor)
        ])

        window.contentView = splitView
        splitView.configurePanes(
            leading: sidebarContainer,
            trailing: editorContainer,
            initialLeadingWidth: 300
        )
        splitView.layoutSubtreeIfNeeded()

        // 1. Initial launch dimensions: sidebar ~300 pt, editor ~739 pt (never crushed to 48 pt!)
        XCTAssertEqual(sidebarContainer.frame.width, 300, accuracy: 2.0)
        XCTAssertGreaterThan(editorContainer.frame.width, 700)

        // 2. Resize narrower to 235 pt via NSSplitView divider move
        splitView.setPosition(235, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        XCTAssertEqual(sidebarContainer.frame.width, 235, accuracy: 2.0)
        XCTAssertGreaterThan(editorContainer.frame.width, 790)

        // 3. Resize wider to 480 pt via NSSplitView divider move
        splitView.setPosition(480, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        XCTAssertEqual(sidebarContainer.frame.width, 480, accuracy: 2.0)
        XCTAssertGreaterThan(editorContainer.frame.width, 550)

        // 4. Verify min/max clamp bounds prevent crushing either pane
        splitView.setSidebarWidth(40)
        XCTAssertEqual(sidebarContainer.frame.width, 220, accuracy: 2.0)

        splitView.setSidebarWidth(995)
        XCTAssertLessThanOrEqual(sidebarContainer.frame.width, 645)
        XCTAssertGreaterThanOrEqual(editorContainer.frame.width, 340)

        // 5. Verify 12 pt wide interactive grab handle at the right ledge
        let drawnDivider = NSRect(x: sidebarContainer.frame.maxX, y: 0, width: 1, height: 680)
        let grabRect = splitView.splitView(
            splitView,
            effectiveRect: drawnDivider,
            forDrawnRect: drawnDivider,
            ofDividerAt: 0
        )
        XCTAssertEqual(grabRect.width, 12.0, accuracy: 0.5)

        // 6. Verify Cmd+Opt+S / top-left toolbar toggle collapse, divider hiding, toggle restore, and Cmd+Opt+0 reset
        let widthBeforeCollapse = sidebarContainer.frame.width
        splitView.toggleLeadingSidebar()
        XCTAssertTrue(splitView.isLeadingCollapsed)
        XCTAssertTrue(sidebarContainer.isHidden)
        XCTAssertTrue(splitView.splitView(splitView, shouldHideDividerAt: 0))
        XCTAssertEqual(splitView.dividerThickness, 0, accuracy: 0.01)
        XCTAssertEqual(editorContainer.frame.width, 1040, accuracy: 2.0)

        splitView.toggleLeadingSidebar()
        XCTAssertFalse(splitView.isLeadingCollapsed)
        XCTAssertFalse(sidebarContainer.isHidden)
        XCTAssertFalse(splitView.splitView(splitView, shouldHideDividerAt: 0))
        XCTAssertGreaterThan(splitView.dividerThickness, 0)
        XCTAssertEqual(sidebarContainer.frame.width, widthBeforeCollapse, accuracy: 2.0)

        splitView.resetSidebarWidth()
        XCTAssertFalse(splitView.isLeadingCollapsed)
        XCTAssertEqual(sidebarContainer.frame.width, 300, accuracy: 2.0)
    }

    @MainActor
    func testSidebarCollapsedStatePersistsAcrossColdRestartsAndRestoresCleanly() {
        let suiteName = "com.tockslip.test.sidebar-state.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SidebarStateStore(defaults: defaults)
        // Clean first launch defaults to open (not collapsed).
        XCTAssertFalse(store.isSidebarCollapsed)

        // Collapse sidebar and persist state.
        store.isSidebarCollapsed = true

        // Simulate a cold app restart / macOS reboot reading from the same UserDefaults domain.
        let reloadedStore = SidebarStateStore(defaults: defaults)
        XCTAssertTrue(reloadedStore.isSidebarCollapsed)

        let rect = NSRect(x: 0, y: 0, width: 1040, height: 680)
        let splitView = TockslipResizableSplitView(frame: rect, defaultLeadingWidth: 300)
        let leading = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 680))
        let trailing = NSView(frame: NSRect(x: 0, y: 0, width: 739, height: 680))
        splitView.configurePanes(
            leading: leading,
            trailing: trailing,
            initialLeadingWidth: 300,
            initialCollapsed: reloadedStore.isSidebarCollapsed
        )

        XCTAssertTrue(splitView.isLeadingCollapsed)
        XCTAssertTrue(leading.isHidden)
        XCTAssertEqual(splitView.dividerThickness, 0, accuracy: 0.01)
        XCTAssertTrue(splitView.splitView(splitView, shouldHideDividerAt: 0))
        XCTAssertEqual(trailing.frame.width, 1040, accuracy: 2.0)

        // Toggle open and persist; next cold restart launches open at 300 pt.
        splitView.toggleLeadingSidebar()
        reloadedStore.isSidebarCollapsed = splitView.isLeadingCollapsed
        XCTAssertFalse(splitView.isLeadingCollapsed)
        XCTAssertFalse(leading.isHidden)
        XCTAssertEqual(leading.frame.width, 300, accuracy: 2.0)

        let thirdLaunchStore = SidebarStateStore(defaults: defaults)
        XCTAssertFalse(thirdLaunchStore.isSidebarCollapsed)
        let splitView2 = TockslipResizableSplitView(frame: rect, defaultLeadingWidth: 300)
        let leading2 = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 680))
        let trailing2 = NSView(frame: NSRect(x: 0, y: 0, width: 739, height: 680))
        splitView2.configurePanes(
            leading: leading2,
            trailing: trailing2,
            initialLeadingWidth: 300,
            initialCollapsed: thirdLaunchStore.isSidebarCollapsed
        )
        XCTAssertFalse(splitView2.isLeadingCollapsed)
        XCTAssertFalse(leading2.isHidden)
        XCTAssertEqual(leading2.frame.width, 300, accuracy: 2.0)
    }
}
