// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation

/// Exhaustive registry of customizable macOS application actions.
/// Vanilla first-startup default assigns **no** shortcut keys to any action.
public enum TockslipShortcutAction: String, CaseIterable, Codable, Sendable {
    case aboutTockslip
    case actualFontSize
    case browseLocalRecoverySnapshots
    case closeWindow
    case copy
    case cut
    case featuresAndUsageGuide
    case findInCurrentSlip
    case masterBooleanSearchAllSlips
    case moveSlipToTrash
    case newUniqueSlip
    case openNoteInNewWindow
    case pastePlainText
    case quitTockslip
    case redo
    case renameCurrentSlipSlug
    case resetSidebarWidth
    case searchOperatorsReference
    case selectAll
    case selectNotesFolder
    case shortcutKeysGuide
    case shortcutKeysSettings
    case switchLightDarkModes
    case toggleHideMarkdownSyntax
    case toggleLaunchAtLogin
    case toggleLineNumbers
    case toggleNotesSidebar
    case toggleWordAndCharacterCountStatusBar
    case undo
    case zoomInFont
    case zoomOutFont

    public var displayName: String {
        switch self {
        case .aboutTockslip: return "About Tockslip"
        case .actualFontSize: return "Actual Font Size"
        case .browseLocalRecoverySnapshots: return "Browse Local Recovery Snapshots"
        case .closeWindow: return "Close Window"
        case .copy: return "Copy"
        case .cut: return "Cut"
        case .featuresAndUsageGuide: return "Features & Usage Guide"
        case .findInCurrentSlip: return "Find in Current Slip"
        case .masterBooleanSearchAllSlips: return "Master Boolean Search All Slips"
        case .moveSlipToTrash: return "Move Slip to Trash"
        case .newUniqueSlip: return "New Unique Slip"
        case .openNoteInNewWindow: return "Open Note in New Window"
        case .pastePlainText: return "Paste Plain Text"
        case .quitTockslip: return "Quit Tockslip"
        case .redo: return "Redo"
        case .renameCurrentSlipSlug: return "Rename Current Slip Slug"
        case .resetSidebarWidth: return "Reset Sidebar Width"
        case .searchOperatorsReference: return "Search Operators & Commands Reference"
        case .selectAll: return "Select All"
        case .selectNotesFolder: return "Select Notes Folder"
        case .shortcutKeysGuide: return "Shortcut Keys"
        case .shortcutKeysSettings: return "Shortcut Keys Settings"
        case .switchLightDarkModes: return "Switch Light/Dark modes"
        case .toggleHideMarkdownSyntax: return "Hide Markdown Syntax"
        case .toggleLaunchAtLogin: return "Launch At Login"
        case .toggleLineNumbers: return "Line Numbers"
        case .toggleNotesSidebar: return "Toggle Notes Sidebar"
        case .toggleWordAndCharacterCountStatusBar: return "Word & Character Count Status Bar"
        case .undo: return "Undo"
        case .zoomInFont: return "Zoom In Font"
        case .zoomOutFont: return "Zoom Out Font"
        }
    }

    public var menuSection: String {
        switch self {
        case .aboutTockslip, .quitTockslip:
            return "Tockslip"
        case .copy, .cut, .findInCurrentSlip, .masterBooleanSearchAllSlips,
             .pastePlainText, .redo, .selectAll, .undo:
            return "Edit"
        case .browseLocalRecoverySnapshots, .closeWindow, .moveSlipToTrash,
             .newUniqueSlip, .renameCurrentSlipSlug, .selectNotesFolder:
            return "File"
        case .featuresAndUsageGuide, .searchOperatorsReference, .shortcutKeysGuide:
            return "Help"
        case .shortcutKeysSettings, .switchLightDarkModes, .toggleHideMarkdownSyntax, .toggleLaunchAtLogin, .toggleLineNumbers, .toggleWordAndCharacterCountStatusBar:
            return "Settings"
        case .actualFontSize, .resetSidebarWidth, .toggleNotesSidebar, .zoomInFont, .zoomOutFont:
            return "View"
        case .openNoteInNewWindow:
            return "Window"
        }
    }

    /// All actions sorted strictly alphabetically by `displayName`.
    public static let allAlphabetical: [TockslipShortcutAction] = Self.allCases.sorted {
        $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
    }
}

/// Serializable representation of a user-assigned macOS keyboard shortcut.
public struct ShortcutBinding: Codable, Equatable, Hashable, Sendable {
    public let keyEquivalent: String
    public let modifierMaskRaw: UInt

    public init(keyEquivalent: String, modifierMask: NSEvent.ModifierFlags) {
        let normalized = Self.normalizedModifierMask(modifierMask)
        self.keyEquivalent = keyEquivalent.lowercased()
        self.modifierMaskRaw = normalized.rawValue
    }

    public init(keyEquivalent: String, modifierMaskRaw: UInt) {
        self.init(
            keyEquivalent: keyEquivalent,
            modifierMask: NSEvent.ModifierFlags(rawValue: modifierMaskRaw)
        )
    }

    public var modifierFlags: NSEvent.ModifierFlags {
        Self.normalizedModifierMask(NSEvent.ModifierFlags(rawValue: modifierMaskRaw))
    }

    public static func normalizedModifierMask(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        flags.intersection([.control, .option, .shift, .command])
    }

    /// Human-readable macOS glyph representation (e.g. `⌥⌘D`, `⇧⌘F`, `⌘⌫`).
    public var displayString: String {
        var parts = ""
        let flags = modifierFlags
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }
        parts.append(Self.displayKeyLabel(for: keyEquivalent))
        return parts
    }

    public static func displayKeyLabel(for keyEquivalent: String) -> String {
        guard let scalar = keyEquivalent.unicodeScalars.first else { return "" }
        switch Int(scalar.value) {
        case NSBackspaceCharacter, NSDeleteCharacter:
            return "⌫"
        case NSDeleteFunctionKey:
            return "⌦"
        case NSCarriageReturnCharacter, NSNewlineCharacter, NSEnterCharacter:
            return "↩"
        case NSTabCharacter:
            return "⇥"
        case 0x20:
            return "Space"
        case NSUpArrowFunctionKey:
            return "↑"
        case NSDownArrowFunctionKey:
            return "↓"
        case NSLeftArrowFunctionKey:
            return "←"
        case NSRightArrowFunctionKey:
            return "→"
        case NSF1FunctionKey...NSF12FunctionKey:
            return "F\(Int(scalar.value) - NSF1FunctionKey + 1)"
        default:
            return keyEquivalent.uppercased()
        }
    }

    /// Extracts a valid `ShortcutBinding` from a live `NSEvent` keyDown event.
    /// Returns `nil` for bare modifier presses or unmodified printable characters.
    public static func from(event: NSEvent) -> ShortcutBinding? {
        guard event.type == .keyDown else { return nil }
        guard let chars = event.charactersIgnoringModifiers, !chars.isEmpty else { return nil }
        let mods = normalizedModifierMask(event.modifierFlags)
        let firstScalar = chars.unicodeScalars.first.map { Int($0.value) } ?? 0
        let isFunctionKey = (NSF1FunctionKey...NSF12FunctionKey).contains(firstScalar)
        // Require at least one primary modifier (Command, Control, or Option) unless it is a Function key.
        let hasPrimaryModifier = !mods.intersection([.command, .control, .option]).isEmpty
        guard hasPrimaryModifier || isFunctionKey else { return nil }
        let key = String(chars.prefix(1)).lowercased()
        return ShortcutBinding(keyEquivalent: key, modifierMask: mods)
    }
}

/// Persistent local store for user-customized macOS shortcut keys.
/// Vanilla first-startup default is empty (zero shortcuts assigned to any action).
public final class ShortcutKeyStore: @unchecked Sendable {
    public static let defaultsKey = "org.crispvane.tockslip.shortcutBindings.v1"

    private let defaults: UserDefaults
    private let key: String
    private var bindings: [TockslipShortcutAction: ShortcutBinding]

    public init(defaults: UserDefaults = .standard, storageKey: String = ShortcutKeyStore.defaultsKey) {
        self.defaults = defaults
        self.key = storageKey
        self.bindings = Self.load(from: defaults, key: storageKey)
    }

    public func binding(for action: TockslipShortcutAction) -> ShortcutBinding? {
        bindings[action]
    }

    public func allBindings() -> [TockslipShortcutAction: ShortcutBinding] {
        bindings
    }

    /// Assigns `binding` to `action`, automatically clearing any previous action that held
    /// the identical key combination so two actions never collide.
    @discardableResult
    public func setBinding(_ binding: ShortcutBinding?, for action: TockslipShortcutAction) -> TockslipShortcutAction? {
        var displacedAction: TockslipShortcutAction?
        if let binding {
            for (existingAction, existingBinding) in bindings where existingAction != action && existingBinding == binding {
                bindings.removeValue(forKey: existingAction)
                displacedAction = existingAction
            }
            bindings[action] = binding
        } else {
            bindings.removeValue(forKey: action)
        }
        persist()
        return displacedAction
    }

    /// Clears every shortcut back to the vanilla first-startup default (zero shortcuts assigned).
    public func resetAllToDefault() {
        bindings.removeAll()
        persist()
    }

    /// Renders the offline `Help -> Shortcut Keys` guide listing every element of the app
    /// strictly alphabetically alongside its currently assigned shortcut (or `Unassigned`).
    public func formattedShortcutKeysGuideText() -> String {
        var lines: [String] = [
            "# Tockslip — Shortcut Keys Guide (Alphabetical)",
            "",
            "Default Policy: On a vanilla installation / first startup, no shortcut keys are",
            "assigned to any element or function in Tockslip. To assign, change, or clear any",
            "shortcut key, open Settings -> Shortcut Keys… from the top menu bar.",
            "",
            "## All App Elements & Shortcut Keys (A–Z)",
            ""
        ]

        for action in TockslipShortcutAction.allAlphabetical {
            let shortcutText = bindings[action]?.displayString ?? "Unassigned"
            let paddedName = action.displayName.padding(toLength: 40, withPad: " ", startingAt: 0)
            let paddedMenu = "[\(action.menuSection)]".padding(toLength: 12, withPad: " ", startingAt: 0)
            lines.append("  \(paddedName) \(paddedMenu) \(shortcutText)")
        }

        lines.append("")
        lines.append("## Managing Your Shortcuts")
        lines.append("")
        lines.append("- Open Settings -> Shortcut Keys… to assign or change any shortcut.")
        lines.append("- Assigning an in-use shortcut automatically moves it to the newly selected action.")
        lines.append("- Click Reset All to Default (None) to return to the vanilla unassigned state.")
        return lines.joined(separator: "\n")
    }

    private func persist() {
        var rawMap: [String: ShortcutBinding] = [:]
        for (action, binding) in bindings {
            rawMap[action.rawValue] = binding
        }
        if let data = try? JSONEncoder().encode(rawMap) {
            defaults.set(data, forKey: key)
        }
    }

    private static func load(from defaults: UserDefaults, key: String) -> [TockslipShortcutAction: ShortcutBinding] {
        guard let data = defaults.data(forKey: key),
              let rawMap = try? JSONDecoder().decode([String: ShortcutBinding].self, from: data) else {
            // Vanilla first startup: no shortcut keys assigned.
            return [:]
        }
        var loaded: [TockslipShortcutAction: ShortcutBinding] = [:]
        for (rawAction, binding) in rawMap {
            if let action = TockslipShortcutAction(rawValue: rawAction) {
                loaded[action] = binding
            }
        }
        return loaded
    }
}

/// Deterministic alphabetical sorter for macOS `NSMenu` dropdowns and nested submenus.
@MainActor
public enum TockslipMenuSorter {
    /// Sorts all non-separator items inside `menu` strictly alphabetically (A–Z)
    /// and recursively sorts any nested submenus.
    public static func sortRecursively(_ menu: NSMenu) {
        let nonSeparators = menu.items.filter { !$0.isSeparatorItem }
        for item in nonSeparators {
            if let submenu = item.submenu {
                sortRecursively(submenu)
            }
        }
        let sorted = nonSeparators.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        menu.removeAllItems()
        for item in sorted {
            menu.addItem(item)
        }
    }
}
