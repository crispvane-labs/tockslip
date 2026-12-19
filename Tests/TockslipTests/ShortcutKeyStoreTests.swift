// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import XCTest
@testable import TockslipCore

final class ShortcutKeyStoreTests: XCTestCase {

    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "org.crispvane.tockslip.shortcuttests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    func testVanillaFirstStartupAssignsZeroShortcutKeys() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ShortcutKeyStore(defaults: defaults)
        XCTAssertTrue(store.allBindings().isEmpty)
        for action in TockslipShortcutAction.allCases {
            XCTAssertNil(store.binding(for: action), "Expected \(action.displayName) to be unassigned by default")
        }
    }

    func testAllActionsAreSortedStrictlyAlphabetically() {
        let names = TockslipShortcutAction.allAlphabetical.map(\.displayName)
        let sorted = names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        XCTAssertEqual(names, sorted)
        XCTAssertEqual(names.count, TockslipShortcutAction.allCases.count)
        XCTAssertTrue(names.contains("Open Note in New Window"))
        XCTAssertTrue(names.contains("Shortcut Keys"))
        XCTAssertTrue(names.contains("Shortcut Keys Settings"))
        XCTAssertTrue(names.contains("Switch Light/Dark modes"))
        XCTAssertEqual(TockslipShortcutAction.openNoteInNewWindow.menuSection, "Window")
    }

    func testAssignPersistConflictResolutionClearAndResetAll() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ShortcutKeyStore(defaults: defaults)
        let cmdN = ShortcutBinding(keyEquivalent: "n", modifierMask: [.command])
        let optCmdD = ShortcutBinding(keyEquivalent: "d", modifierMask: [.command, .option])

        XCTAssertNil(store.setBinding(cmdN, for: .newUniqueSlip))
        XCTAssertNil(store.setBinding(optCmdD, for: .switchLightDarkModes))
        XCTAssertEqual(store.binding(for: .newUniqueSlip)?.displayString, "⌘N")
        XCTAssertEqual(store.binding(for: .switchLightDarkModes)?.displayString, "⌥⌘D")

        // Persists across reload
        let reloaded = ShortcutKeyStore(defaults: defaults)
        XCTAssertEqual(reloaded.binding(for: .newUniqueSlip), cmdN)
        XCTAssertEqual(reloaded.binding(for: .switchLightDarkModes), optCmdD)

        // Assigning duplicate shortcut displaces previous holder cleanly
        let displaced = reloaded.setBinding(cmdN, for: .closeWindow)
        XCTAssertEqual(displaced, .newUniqueSlip)
        XCTAssertNil(reloaded.binding(for: .newUniqueSlip))
        XCTAssertEqual(reloaded.binding(for: .closeWindow), cmdN)

        // Clear single action
        reloaded.setBinding(nil, for: .closeWindow)
        XCTAssertNil(reloaded.binding(for: .closeWindow))
        XCTAssertEqual(reloaded.binding(for: .switchLightDarkModes), optCmdD)

        // Reset all returns to vanilla unassigned state
        reloaded.resetAllToDefault()
        XCTAssertTrue(reloaded.allBindings().isEmpty)
        let afterReset = ShortcutKeyStore(defaults: defaults)
        XCTAssertTrue(afterReset.allBindings().isEmpty)
    }

    func testShortcutKeysGuideListsAllElementsAlphabeticallyWithLiveBindings() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ShortcutKeyStore(defaults: defaults)
        let vanillaGuide = store.formattedShortcutKeysGuideText()
        XCTAssertTrue(vanillaGuide.contains("Shortcut Keys Guide (Alphabetical)"))
        XCTAssertTrue(vanillaGuide.contains("no shortcut keys are"))
        XCTAssertTrue(vanillaGuide.contains("Unassigned"))

        // Verify strict alphabetical order in rendered guide output
        let aboutRange = vanillaGuide.range(of: "About Tockslip")!
        let newSlipRange = vanillaGuide.range(of: "New Unique Slip")!
        let zoomOutRange = vanillaGuide.range(of: "Zoom Out Font")!
        XCTAssertLessThan(aboutRange.lowerBound, newSlipRange.lowerBound)
        XCTAssertLessThan(newSlipRange.lowerBound, zoomOutRange.lowerBound)

        // After user assigns a shortcut, guide reflects it immediately
        store.setBinding(ShortcutBinding(keyEquivalent: "d", modifierMask: [.command, .option]), for: .switchLightDarkModes)
        let updatedGuide = store.formattedShortcutKeysGuideText()
        XCTAssertTrue(updatedGuide.contains("⌥⌘D"))
    }

    @MainActor
    func testMenuSorterSortsDropdownAndNestedSubmenusAlphabetically() {
        let menu = NSMenu(title: "Help")
        menu.addItem(withTitle: "Shortcut Keys", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Features & Usage Guide", action: nil, keyEquivalent: "")

        let subItem = NSMenuItem(title: "Insert Search Operator", action: nil, keyEquivalent: "")
        let subMenu = NSMenu(title: "Insert Search Operator")
        subMenu.addItem(withTitle: "tag: — Filter by tag", action: nil, keyEquivalent: "")
        subMenu.addItem(withTitle: "after: — Date lower bound", action: nil, keyEquivalent: "")
        subMenu.addItem(withTitle: "has:tag — Tagged notes", action: nil, keyEquivalent: "")
        subItem.submenu = subMenu
        menu.addItem(subItem)

        TockslipMenuSorter.sortRecursively(menu)

        XCTAssertEqual(
            menu.items.map(\.title),
            ["Features & Usage Guide", "Insert Search Operator", "Shortcut Keys"]
        )
        XCTAssertEqual(
            subMenu.items.map(\.title),
            ["after: — Date lower bound", "has:tag — Tagged notes", "tag: — Filter by tag"]
        )
    }
}
