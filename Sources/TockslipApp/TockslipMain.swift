// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import TockslipCore

private final class SearchGenerationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0

    func next() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        generation &+= 1
        return generation
    }

    func isCurrent(_ token: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == token
    }
}

@main
@MainActor
final class TockslipApplicationDelegate: NSObject, NSApplicationDelegate, NSToolbarDelegate, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate {
    private static let bookmarkDefaultsKey = "TockslipSelectedFolderBookmarkV1"
    private static let darkModeDefaultsKey = "TockslipDarkModeOverrideV1"
    private static let mainToolbarIdentifier = NSToolbar.Identifier("TockslipMainToolbar")
    private static let toggleSidebarToolbarItemIdentifier = NSToolbarItem.Identifier("TockslipToggleSidebar")
    private var darkModeMenuItem: NSMenuItem?
    private var toggleSidebarMenuItem: NSMenuItem?
    private var toggleSidebarToolbarItem: NSToolbarItem?

    private var mainWindow: NSWindow!
    private var mainSplitView: TockslipResizableSplitView!
    private var helpWindow: NSWindow?
    private var featuresGuideWindow: NSWindow?
    private var snapshotsWindow: NSWindow?
    private var snapshotsTableView: NSTableView?
    private var snapshotPreviewView: InertPlainTextView?
    private var masterSearchField: NSSearchField!
    private var notesTableView: NSTableView!
    private var editorTextView: InertPlainTextView!
    private var conflictBannerLabel: NSTextField!

    private var folderController: VaultFolderController!
    private var snapshotStore: SnapshotRecoveryStore!
    private var directoryWatcher: VaultDirectoryWatcher?
    private var activeSecurityScopedURL: URL?
    private var visibleNotes: [VaultNoteEntry] = []
    private var availableSnapshots: [SnapshotRecord] = []
    private var currentSession = ActiveNoteSession()
    private var saveDebounceWorkItem: DispatchWorkItem?
    private var autoSlugWorkItem: DispatchWorkItem?
    private var isProgrammaticBufferLoad = false
    private var isProgrammaticTableSelection = false
    private let searchQueue = DispatchQueue(label: "org.crispvane.tockslip.search", qos: .userInitiated)
    private let searchCounter = SearchGenerationCounter()

    static func main() {
        // Prevent macOS AppKit from auto-injecting "Emoji & Symbols" into the Edit menu.
        UserDefaults.standard.set(true, forKey: "NSDisabledCharacterPaletteMenuItem")
        let app = NSApplication.shared
        let delegate = TockslipApplicationDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let initialFolder = resolveInitialVaultFolder()
        configureVaultFolder(initialFolder)

        buildMainMenu()
        buildMainWindow()
        applySavedAppearancePreference()
        refreshNotesList(synchronous: true)

        // Launch directly into a fresh empty slip with the body caret blinking at Line 1, Col 0.
        startNewEmptySlipSession()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            mainWindow?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        directoryWatcher?.stop()
        flushCurrentSession(freezeFilename: true)
        snapshotStore?.pruneSnapshots(maxPerNoteBucket: 50)
        activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
    }

    // MARK: - Vault Folder & Live Cloud-Sync Watcher Setup

    private func configureVaultFolder(_ folderURL: URL) {
        directoryWatcher?.stop()
        folderController = VaultFolderController(rootFolderURL: folderURL)
        snapshotStore = SnapshotRecoveryStore(snapshotsRootURL: folderController.snapshotsFolderURL)

        directoryWatcher = VaultDirectoryWatcher(url: folderURL, debounceInterval: 0.05) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleExternalDirectoryChange()
            }
        }
        _ = directoryWatcher?.start()
    }

    private func handleExternalDirectoryChange() {
        if let outcome = try? folderController.inspectExternalModification(for: currentSession) {
            switch outcome {
            case .unchanged:
                break
            case .cleanHotReloaded(let updatedText):
                let savedRange = editorTextView.selectedRange()
                isProgrammaticBufferLoad = true
                editorTextView.string = updatedText
                editorTextView.applyTwoPrimitiveStyling()
                let clampedLoc = min(savedRange.location, (updatedText as NSString).length)
                editorTextView.setSelectedRange(NSRange(location: clampedLoc, length: 0))
                isProgrammaticBufferLoad = false
            case .dirtyRequiresConflictFork:
                persistActiveBuffer(allowAutoSlug: false)
            }
        }
        refreshNotesListPreservingEditorCaret()
    }

    private func resolveInitialVaultFolder() -> URL {
        if let envVaultPath = ProcessInfo.processInfo.environment["TOCKSLIP_VAULT_PATH"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !envVaultPath.isEmpty {
            let overrideURL = URL(fileURLWithPath: envVaultPath, isDirectory: true).standardizedFileURL
            try? FileManager.default.createDirectory(at: overrideURL, withIntermediateDirectories: true)
            return overrideURL
        }

        if let data = UserDefaults.standard.data(forKey: Self.bookmarkDefaultsKey) {
            var isStale = false
            if let restored = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                if restored.startAccessingSecurityScopedResource() {
                    activeSecurityScopedURL = restored
                    if isStale,
                       let refreshed = try? restored.bookmarkData(
                           options: [.withSecurityScope],
                           includingResourceValuesForKeys: nil,
                           relativeTo: nil
                       ) {
                        UserDefaults.standard.set(refreshed, forKey: Self.bookmarkDefaultsKey)
                    }
                    return restored
                }
            }
        }

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let defaultVault = docs.appendingPathComponent("Tockslip Notes", isDirectory: true)
        try? FileManager.default.createDirectory(at: defaultVault, withIntermediateDirectories: true)
        return defaultVault
    }

    // MARK: - Window Construction (Zero Counters, Zero Tags Button, 2-Primitive Editor)

    private func buildMainWindow() {
        let initialRect = NSRect(x: 0, y: 0, width: 1040, height: 680)
        mainWindow = NSWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        mainWindow.isReleasedWhenClosed = false
        mainWindow.contentMinSize = NSSize(width: 640, height: 420)
        mainWindow.center()
        mainWindow.title = "Tockslip — \(folderController.rootFolderURL.lastPathComponent)"
        mainWindow.toolbarStyle = .unifiedCompact
        mainWindow.backgroundColor = TockslipMonochromePalette.background

        let toolbar = NSToolbar(identifier: Self.mainToolbarIdentifier)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        mainWindow.toolbar = toolbar

        mainSplitView = TockslipResizableSplitView(
            frame: initialRect,
            minimumLeadingWidth: 220,
            minimumTrailingWidth: 340,
            maximumLeadingFraction: 0.62,
            defaultLeadingWidth: 300,
            interactiveGrabThickness: 12
        )
        mainSplitView.autoresizingMask = [.width, .height]

        let sidebarContainer = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 680))
        sidebarContainer.wantsLayer = true

        masterSearchField = NSSearchField()
        masterSearchField.placeholderString = ""
        masterSearchField.delegate = self
        masterSearchField.focusRingType = .none
        masterSearchField.drawsBackground = true
        masterSearchField.backgroundColor = TockslipMonochromePalette.background
        masterSearchField.textColor = TockslipMonochromePalette.foreground
        masterSearchField.wantsLayer = true
        masterSearchField.layer?.borderWidth = 1
        masterSearchField.layer?.cornerRadius = 6
        masterSearchField.translatesAutoresizingMaskIntoConstraints = false
        masterSearchField.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        masterSearchField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        masterSearchField.setAccessibilityLabel("Master Boolean Search Box")

        notesTableView = NSTableView()
        notesTableView.headerView = nil
        notesTableView.rowHeight = 28
        notesTableView.style = .plain
        notesTableView.backgroundColor = TockslipMonochromePalette.background
        notesTableView.focusRingType = .none
        notesTableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SlipColumn"))
        col.title = "Slips"
        col.minWidth = 120
        col.width = 276
        col.resizingMask = .autoresizingMask
        notesTableView.addTableColumn(col)
        notesTableView.dataSource = self
        notesTableView.delegate = self
        notesTableView.setAccessibilityLabel("Chronological Notes List")

        let tableScroll = NSScrollView()
        tableScroll.documentView = notesTableView
        tableScroll.hasVerticalScroller = true
        tableScroll.drawsBackground = true
        tableScroll.backgroundColor = TockslipMonochromePalette.background
        tableScroll.translatesAutoresizingMaskIntoConstraints = false

        sidebarContainer.addSubview(masterSearchField)
        sidebarContainer.addSubview(tableScroll)

        // Leave 6 pt trailing clearance before the right ledge so the vertical scrollbar
        // never intercepts hover or click-drag events on the 12 pt split-view divider handle.
        NSLayoutConstraint.activate([
            masterSearchField.topAnchor.constraint(equalTo: sidebarContainer.topAnchor, constant: 12),
            masterSearchField.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 12),
            masterSearchField.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -12),
            masterSearchField.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

            tableScroll.topAnchor.constraint(equalTo: masterSearchField.bottomAnchor, constant: 10),
            tableScroll.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
            tableScroll.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -6),
            tableScroll.bottomAnchor.constraint(equalTo: sidebarContainer.bottomAnchor)
        ])

        let editorContainer = NSView(frame: NSRect(x: 0, y: 0, width: 739, height: 680))
        editorContainer.wantsLayer = true

        conflictBannerLabel = NSTextField(labelWithString: "")
        conflictBannerLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        conflictBannerLabel.textColor = TockslipMonochromePalette.foreground
        conflictBannerLabel.drawsBackground = true
        conflictBannerLabel.backgroundColor = TockslipMonochromePalette.background
        conflictBannerLabel.lineBreakMode = .byTruncatingMiddle
        conflictBannerLabel.isHidden = true
        conflictBannerLabel.translatesAutoresizingMaskIntoConstraints = false
        // Crucial: prevent empty ("") 0-pt intrinsic width label from hugging editorContainer down to 48 pt!
        conflictBannerLabel.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        conflictBannerLabel.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)

        editorTextView = InertPlainTextView()
        editorTextView.delegate = self
        editorTextView.isVerticallyResizable = true
        editorTextView.isHorizontallyResizable = false
        editorTextView.autoresizingMask = [.width]
        editorTextView.onEscapeFocusExit = { [weak self] in
            guard let self else { return }
            if self.mainSplitView.isLeadingCollapsed {
                self.mainSplitView.toggleLeadingSidebar()
                self.syncSidebarToggleUIState()
            }
            self.mainWindow.makeFirstResponder(self.masterSearchField)
        }

        let editorScroll = NSScrollView()
        editorScroll.documentView = editorTextView
        editorScroll.hasVerticalScroller = true
        editorScroll.drawsBackground = true
        editorScroll.backgroundColor = TockslipMonochromePalette.background
        editorScroll.translatesAutoresizingMaskIntoConstraints = false

        editorContainer.addSubview(conflictBannerLabel)
        editorContainer.addSubview(editorScroll)

        NSLayoutConstraint.activate([
            conflictBannerLabel.topAnchor.constraint(equalTo: editorContainer.topAnchor, constant: 6),
            conflictBannerLabel.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor, constant: 24),
            conflictBannerLabel.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor, constant: -24),

            editorScroll.topAnchor.constraint(equalTo: conflictBannerLabel.bottomAnchor, constant: 4),
            editorScroll.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            editorScroll.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor),
            editorScroll.bottomAnchor.constraint(equalTo: editorContainer.bottomAnchor)
        ])

        mainWindow.contentView = mainSplitView
        mainSplitView.configurePanes(
            leading: sidebarContainer,
            trailing: editorContainer,
            initialLeadingWidth: 300
        )
        syncSidebarToggleUIState()
        refreshMonochromeChrome(isDark: isEffectiveDarkAppearance())
        mainWindow.makeKeyAndOrderFront(nil)
    }

    // MARK: - NSToolbarDelegate (Top-Left Toggle Sidebar Button)

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.toggleSidebarToolbarItemIdentifier]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.toggleSidebarToolbarItemIdentifier]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard itemIdentifier == Self.toggleSidebarToolbarItemIdentifier else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = "Toggle Sidebar"
        item.paletteLabel = "Toggle Sidebar"
        item.toolTip = "Hide Sidebar (⌥⌘S)"
        item.isNavigational = true
        item.image = NSImage(
            systemSymbolName: "sidebar.left",
            accessibilityDescription: "Toggle Sidebar"
        )
        item.target = self
        item.action = #selector(handleToggleSidebar(_:))
        toggleSidebarToolbarItem = item
        return item
    }

    // MARK: - macOS Menu Bar + View Zoom + Snapshot Recovery + Offline Zero-PII `Help`

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Tockslip", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())

        let settingsMenuItem = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        let settingsMenu = NSMenu(title: "Settings")
        let switchLightDarkItem = NSMenuItem(
            title: "Switch Light/Dark modes",
            action: #selector(handleToggleDarkMode(_:)),
            keyEquivalent: "d"
        )
        switchLightDarkItem.keyEquivalentModifierMask = [.command, .option]
        darkModeMenuItem = switchLightDarkItem
        settingsMenu.addItem(switchLightDarkItem)
        settingsMenuItem.submenu = settingsMenu
        appMenu.addItem(settingsMenuItem)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Tockslip", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // File Menu
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Unique Slip", action: #selector(handleNewSlipCommand(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Select Notes Folder…", action: #selector(handleSelectFolderCommand(_:)), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Rename Current Slip Slug…", action: #selector(handleManualRenameCommand(_:)), keyEquivalent: "r")

        let snapshotsItem = NSMenuItem(
            title: "Browse Local Recovery Snapshots…",
            action: #selector(handleOpenSnapshotsBrowser(_:)),
            keyEquivalent: "R"
        )
        snapshotsItem.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(snapshotsItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(.separator())
        let trashItem = NSMenuItem(
            title: "Move Slip to Trash",
            action: #selector(handleMoveToTrashCommand(_:)),
            keyEquivalent: String(UnicodeScalar(NSBackspaceCharacter)!)
        )
        trashItem.keyEquivalentModifierMask = [.command]
        fileMenu.addItem(trashItem)
        fileMenuItem.submenu = fileMenu

        // Edit & Search Menu
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste Plain Text", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())

        let inNoteFind = NSMenuItem(title: "Find in Current Slip…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        inNoteFind.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        editMenu.addItem(inNoteFind)

        let masterSearch = NSMenuItem(title: "Master Boolean Search All Slips…", action: #selector(handleFocusMasterSearch(_:)), keyEquivalent: "F")
        masterSearch.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(masterSearch)
        editMenuItem.submenu = editMenu

        // View Menu (WCAG 2.2 AA SF Mono Font Zoom + Sidebar Toggle & Reset)
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        let toggleSidebarItem = NSMenuItem(
            title: "Hide Notes Sidebar",
            action: #selector(handleToggleSidebar(_:)),
            keyEquivalent: "s"
        )
        toggleSidebarItem.keyEquivalentModifierMask = [.command, .option]
        toggleSidebarMenuItem = toggleSidebarItem
        viewMenu.addItem(toggleSidebarItem)

        let resetSidebarItem = NSMenuItem(
            title: "Reset Sidebar Width",
            action: #selector(handleResetSidebarWidth(_:)),
            keyEquivalent: "0"
        )
        resetSidebarItem.keyEquivalentModifierMask = [.command, .option]
        viewMenu.addItem(resetSidebarItem)
        viewMenu.addItem(.separator())

        viewMenu.addItem(withTitle: "Zoom In Font", action: #selector(handleZoomInFont(_:)), keyEquivalent: "+")
        let eqZoom = NSMenuItem(title: "Zoom In Font (Alternate)", action: #selector(handleZoomInFont(_:)), keyEquivalent: "=")
        eqZoom.isAlternate = true
        viewMenu.addItem(eqZoom)
        viewMenu.addItem(withTitle: "Zoom Out Font", action: #selector(handleZoomOutFont(_:)), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Actual Font Size", action: #selector(handleResetFontZoom(_:)), keyEquivalent: "0")
        viewMenuItem.submenu = viewMenu

        // Help Menu (Static Zero-PII Typed Search Operator Catalog + Features & Usage Guide)
        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(
            withTitle: "Search Operators & Commands Reference",
            action: #selector(handleOpenHelpReference(_:)),
            keyEquivalent: "?"
        )
        helpMenu.addItem(.separator())

        helpMenu.addItem(
            withTitle: "Features & Usage Guide",
            action: #selector(handleOpenFeaturesGuide(_:)),
            keyEquivalent: ""
        )
        helpMenu.addItem(.separator())

        let insertSubmenuItem = NSMenuItem(title: "Insert Search Operator", action: nil, keyEquivalent: "")
        let insertSubmenu = NSMenu(title: "Insert Search Operator")
        for (idx, op) in HelpCatalog.operators.enumerated() {
            let item = NSMenuItem(
                title: "\(op.syntax) — \(op.summary)",
                action: #selector(handleInsertHelpOperator(_:)),
                keyEquivalent: ""
            )
            item.tag = idx
            insertSubmenu.addItem(item)
        }
        insertSubmenuItem.submenu = insertSubmenu
        helpMenu.addItem(insertSubmenuItem)
        helpMenuItem.submenu = helpMenu

        NSApp.mainMenu = mainMenu
        NSApp.helpMenu = helpMenu
    }

    // MARK: - Actions & Session Lifecycle

    private func showBanner(_ message: String, isError: Bool = false) {
        conflictBannerLabel.stringValue = message
        conflictBannerLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: isError ? .bold : .medium)
        conflictBannerLabel.textColor = TockslipMonochromePalette.foreground
        conflictBannerLabel.isHidden = false
    }

    private func hideBanner() {
        conflictBannerLabel.isHidden = true
    }

    @objc private func handleNewSlipCommand(_ sender: Any?) {
        if !mainWindow.isVisible {
            mainWindow.makeKeyAndOrderFront(nil)
        }
        flushCurrentSession(freezeFilename: true)
        startNewEmptySlipSession()
    }

    @objc private func handleToggleSidebar(_ sender: Any?) {
        mainSplitView?.toggleLeadingSidebar()
        syncSidebarToggleUIState()
        if mainSplitView?.isLeadingCollapsed == true {
            mainWindow.makeFirstResponder(editorTextView)
        }
    }

    private func syncSidebarToggleUIState() {
        let collapsed = mainSplitView?.isLeadingCollapsed ?? false
        toggleSidebarMenuItem?.title = collapsed ? "Show Notes Sidebar" : "Hide Notes Sidebar"
        toggleSidebarToolbarItem?.toolTip = collapsed ? "Show Sidebar (⌥⌘S)" : "Hide Sidebar (⌥⌘S)"
    }

    @objc private func handleResetSidebarWidth(_ sender: Any?) {
        mainSplitView?.resetSidebarWidth()
        syncSidebarToggleUIState()
    }

    @objc private func handleZoomInFont(_ sender: Any?) {
        editorTextView.zoomInFont()
    }

    @objc private func handleZoomOutFont(_ sender: Any?) {
        editorTextView.zoomOutFont()
    }

    @objc private func handleResetFontZoom(_ sender: Any?) {
        editorTextView.resetFontZoom()
    }

    private func isEffectiveDarkAppearance() -> Bool {
        if let stored = UserDefaults.standard.object(forKey: Self.darkModeDefaultsKey) as? Bool {
            return stored
        }
        return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func applySavedAppearancePreference() {
        let isDark: Bool
        if let stored = UserDefaults.standard.object(forKey: Self.darkModeDefaultsKey) as? Bool {
            isDark = stored
            NSApp.appearance = NSAppearance(named: stored ? .darkAqua : .aqua)
        } else {
            isDark = isEffectiveDarkAppearance()
        }
        darkModeMenuItem?.state = isDark ? .on : .off
        refreshMonochromeChrome(isDark: isDark)
    }

    @objc private func handleToggleDarkMode(_ sender: Any?) {
        let nextDark = !isEffectiveDarkAppearance()
        UserDefaults.standard.set(nextDark, forKey: Self.darkModeDefaultsKey)
        NSApp.appearance = NSAppearance(named: nextDark ? .darkAqua : .aqua)
        darkModeMenuItem?.state = nextDark ? .on : .off
        refreshMonochromeChrome(isDark: nextDark)
        editorTextView.applyTwoPrimitiveStyling()
    }

    private func refreshMonochromeChrome(isDark: Bool) {
        let bgCG: CGColor = isDark ? NSColor.black.cgColor : NSColor.white.cgColor
        let outlineCG: CGColor = isDark ? NSColor.white.cgColor : NSColor.black.cgColor
        mainWindow?.backgroundColor = isDark ? .black : .white
        if let splitSubviews = mainSplitView?.subviews {
            for pane in splitSubviews {
                pane.wantsLayer = true
                pane.layer?.backgroundColor = bgCG
            }
        }
        masterSearchField?.layer?.backgroundColor = bgCG
        masterSearchField?.layer?.borderColor = outlineCG
        masterSearchField?.layer?.borderWidth = 1
        mainSplitView?.needsDisplay = true
        notesTableView?.needsDisplay = true
    }

    private func startNewEmptySlipSession() {
        hideBanner()
        currentSession = ActiveNoteSession(creationDate: Date())
        directoryWatcher?.setActiveFileURL(nil)
        isProgrammaticBufferLoad = true
        editorTextView.string = ""
        editorTextView.applyTwoPrimitiveStyling()
        isProgrammaticBufferLoad = false
        isProgrammaticTableSelection = true
        notesTableView.deselectAll(nil)
        isProgrammaticTableSelection = false
        editorTextView.focusBodyCaretAtStart(in: mainWindow)
    }

    @objc private func handleFocusMasterSearch(_ sender: Any?) {
        if mainSplitView.isLeadingCollapsed {
            mainSplitView.toggleLeadingSidebar()
            syncSidebarToggleUIState()
        }
        mainWindow.makeFirstResponder(masterSearchField)
    }

    @objc private func handleSelectFolderCommand(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Notes Folder"

        if panel.runModal() == .OK, let pickedURL = panel.url {
            flushCurrentSession(freezeFilename: true)
            activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
            activeSecurityScopedURL = nil

            if let bookmark = try? pickedURL.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                UserDefaults.standard.set(bookmark, forKey: Self.bookmarkDefaultsKey)
                _ = pickedURL.startAccessingSecurityScopedResource()
                activeSecurityScopedURL = pickedURL
            }

            configureVaultFolder(pickedURL)
            mainWindow.title = "Tockslip — \(pickedURL.lastPathComponent)"
            refreshNotesList(synchronous: true)
            startNewEmptySlipSession()
        }
    }

    @objc private func handleManualRenameCommand(_ sender: Any?) {
        guard currentSession.fileURL != nil else { return }
        let alert = NSAlert()
        alert.messageText = "Rename Slip Slug"
        alert.informativeText = "Enter a new slug (sanitized automatically for macOS, Windows, Linux, ChromeOS, AluminiumOS, iOS, and Android):"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        input.stringValue = currentSession.buffer.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        alert.accessoryView = input

        if alert.runModal() == .alertFirstButtonReturn {
            do {
                if let renamedURL = try folderController.manualRenameSession(currentSession, newTitleText: input.stringValue) {
                    directoryWatcher?.setActiveFileURL(renamedURL)
                    hideBanner()
                }
            } catch {
                showBanner("NOT RENAMED — Target filename already exists or notes folder is unavailable.", isError: true)
            }
            refreshNotesList(synchronous: true)
            editorTextView.window?.makeFirstResponder(editorTextView)
        }
    }

    @objc private func handleMoveToTrashCommand(_ sender: Any?) {
        guard let url = currentSession.fileURL else {
            startNewEmptySlipSession()
            return
        }
        do {
            _ = try folderController.moveNoteToSystemTrash(at: url)
            refreshNotesList(synchronous: true)
            startNewEmptySlipSession()
        } catch {
            showBanner("NOT TRASHED — Unable to move current slip to System Trash.", isError: true)
        }
    }

    // MARK: - Local Rolling Snapshot Recovery Browser (`Cmd + Shift + R`)

    @objc private func handleOpenSnapshotsBrowser(_ sender: Any?) {
        flushCurrentSession(freezeFilename: false)
        availableSnapshots = snapshotStore.listAllSnapshots()

        if snapshotsWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 820, height: 520),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.isReleasedWhenClosed = false
            win.center()
            win.title = "Tockslip — Local 5-Minute Recovery Snapshots"

            let container = NSView(frame: NSRect(x: 0, y: 0, width: 820, height: 520))
            let split = TockslipResizableSplitView(
                frame: NSRect(x: 0, y: 0, width: 820, height: 470),
                minimumLeadingWidth: 220,
                minimumTrailingWidth: 280,
                maximumLeadingFraction: 0.65,
                defaultLeadingWidth: 320,
                interactiveGrabThickness: 12
            )
            split.translatesAutoresizingMaskIntoConstraints = false

            let snapTable = NSTableView()
            snapTable.headerView = nil
            snapTable.rowHeight = 28
            snapTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SnapshotColumn"))
            col.minWidth = 120
            col.width = 300
            col.resizingMask = .autoresizingMask
            snapTable.addTableColumn(col)
            snapTable.dataSource = self
            snapTable.delegate = self
            snapTable.setAccessibilityLabel("Local Recovery Snapshots List")
            self.snapshotsTableView = snapTable

            let leftScroll = NSScrollView()
            leftScroll.documentView = snapTable
            leftScroll.hasVerticalScroller = true

            let preview = InertPlainTextView()
            preview.isEditable = false
            preview.setAccessibilityLabel("Snapshot Plain-Text Preview")
            self.snapshotPreviewView = preview

            let rightScroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 499, height: 470))
            preview.configureForScrollView(rightScroll)

            let restoreButton = NSButton(
                title: "Restore Selected Snapshot as New Slip",
                target: self,
                action: #selector(handleRestoreSelectedSnapshot(_:))
            )
            restoreButton.bezelStyle = .rounded
            restoreButton.translatesAutoresizingMaskIntoConstraints = false

            container.addSubview(split)
            container.addSubview(restoreButton)

            NSLayoutConstraint.activate([
                split.topAnchor.constraint(equalTo: container.topAnchor),
                split.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                split.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                split.bottomAnchor.constraint(equalTo: restoreButton.topAnchor, constant: -10),

                restoreButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
                restoreButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
                restoreButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 28)
            ])

            win.contentView = container
            container.layoutSubtreeIfNeeded()
            split.configurePanes(leading: leftScroll, trailing: rightScroll, initialLeadingWidth: 320)
            snapshotsWindow = win
        }

        snapshotsTableView?.reloadData()
        if !availableSnapshots.isEmpty {
            snapshotsTableView?.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            updateSnapshotPreview()
        } else {
            snapshotPreviewView?.string = "No local recovery snapshots recorded yet."
        }
        snapshotsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func handleRestoreSelectedSnapshot(_ sender: Any?) {
        guard let row = snapshotsTableView?.selectedRow,
              availableSnapshots.indices.contains(row) else { return }
        let record = availableSnapshots[row]
        do {
            let restoredURL = try snapshotStore.restoreSnapshotAsNewSlip(record, into: folderController)
            snapshotsWindow?.close()
            let readRes = try folderController.readNoteResultCoordinated(at: restoredURL)
            currentSession = ActiveNoteSession(
                existingURL: restoredURL,
                content: readRes.text,
                isNonUTF8Legacy: !readRes.isValidUTF8,
                rawDiskSHA256: readRes.rawSHA256
            )
            directoryWatcher?.setActiveFileURL(restoredURL)
            hideBanner()
            refreshNotesList(synchronous: true)
            isProgrammaticBufferLoad = true
            editorTextView.string = readRes.text
            editorTextView.applyTwoPrimitiveStyling()
            isProgrammaticBufferLoad = false
            editorTextView.focusBodyCaretAtStart(in: mainWindow)
        } catch {
            showBanner("NOT RESTORED — Unable to restore snapshot into the notes folder.", isError: true)
        }
    }

    private func updateSnapshotPreview() {
        guard let row = snapshotsTableView?.selectedRow,
              availableSnapshots.indices.contains(row),
              let preview = snapshotPreviewView else { return }
        let text = (try? snapshotStore.readSnapshotContent(availableSnapshots[row])) ?? ""
        preview.string = text
        preview.applyTwoPrimitiveStyling()
    }

    @objc private func handleOpenHelpReference(_ sender: Any?) {
        if let existing = helpWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let helpRect = NSRect(x: 0, y: 0, width: 760, height: 560)
        let win = NSWindow(
            contentRect: helpRect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.contentMinSize = NSSize(width: 480, height: 360)
        win.center()
        win.title = "Tockslip — Search Operators & Commands Reference"

        let scroll = NSScrollView(frame: helpRect)
        scroll.autoresizingMask = [.width, .height]

        let textView = InertPlainTextView()
        textView.isEditable = false
        textView.setAccessibilityLabel("Search Operators and Commands Reference")
        textView.string = HelpCatalog.formattedReferenceText()
        textView.applyTwoPrimitiveStyling()
        textView.configureForScrollView(scroll)

        win.contentView = scroll
        win.makeKeyAndOrderFront(nil)
        textView.scrollToBeginningOfDocument(nil)
        helpWindow = win
    }

    @objc private func handleOpenFeaturesGuide(_ sender: Any?) {
        if let existing = featuresGuideWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let guideRect = NSRect(x: 0, y: 0, width: 820, height: 620)
        let win = NSWindow(
            contentRect: guideRect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.contentMinSize = NSSize(width: 520, height: 380)
        win.center()
        win.title = "Tockslip — Features & Usage Guide"

        let scroll = NSScrollView(frame: guideRect)
        scroll.autoresizingMask = [.width, .height]

        let textView = InertPlainTextView()
        textView.isEditable = false
        textView.setAccessibilityLabel("Tockslip Features and Usage Guide")
        textView.string = HelpCatalog.formattedFeaturesAndUsageGuideText()
        textView.applyTwoPrimitiveStyling()
        textView.configureForScrollView(scroll)

        win.contentView = scroll
        win.makeKeyAndOrderFront(nil)
        textView.scrollToBeginningOfDocument(nil)
        featuresGuideWindow = win
    }

    @objc private func handleInsertHelpOperator(_ sender: NSMenuItem) {
        let idx = sender.tag
        guard HelpCatalog.operators.indices.contains(idx) else { return }
        let template = HelpCatalog.operators[idx].insertTemplate
        let existing = masterSearchField.stringValue.trimmingCharacters(in: .whitespaces)
        masterSearchField.stringValue = existing.isEmpty ? template : "\(existing) \(template)"
        mainWindow.makeFirstResponder(masterSearchField)
        refreshNotesList()
    }

    // MARK: - NSTextViewDelegate & Debounced Persistence

    func textDidChange(_ notification: Notification) {
        guard !isProgrammaticBufferLoad else { return }
        currentSession.buffer = editorTextView.string
        currentSession.isDirty = true

        let sel = editorTextView.selectedRange()
        editorTextView.applyTwoPrimitiveStyling()
        editorTextView.setSelectedRange(sel)

        scheduleDebouncedSaveAndSlug()
    }

    private func scheduleDebouncedSaveAndSlug() {
        saveDebounceWorkItem?.cancel()
        autoSlugWorkItem?.cancel()

        let quickSave = DispatchWorkItem { [weak self] in
            self?.persistActiveBuffer(allowAutoSlug: false)
        }
        saveDebounceWorkItem = quickSave
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: quickSave)

        if !currentSession.isFilenameFrozen {
            let slugSave = DispatchWorkItem { [weak self] in
                self?.persistActiveBuffer(allowAutoSlug: true)
            }
            autoSlugWorkItem = slugSave
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: slugSave)
        }
    }

    private func persistActiveBuffer(allowAutoSlug: Bool) {
        do {
            let outcome = try folderController.saveSession(
                currentSession,
                allowAutoSlugRename: allowAutoSlug
            )
            switch outcome {
            case .emptyDraftNotPersisted, .unchangedClean:
                break
            case .adoptedExternalChange(let updatedText):
                let savedRange = editorTextView.selectedRange()
                isProgrammaticBufferLoad = true
                editorTextView.string = updatedText
                editorTextView.applyTwoPrimitiveStyling()
                let clampedLoc = min(savedRange.location, (updatedText as NSString).length)
                editorTextView.setSelectedRange(NSRange(location: clampedLoc, length: 0))
                isProgrammaticBufferLoad = false
                refreshNotesListPreservingEditorCaret()
            case .skippedExternalDeletion:
                showBanner("Current slip was removed externally from the notes folder.", isError: false)
                refreshNotesListPreservingEditorCaret()
            case .saved(let savedURL):
                directoryWatcher?.setActiveFileURL(savedURL)
                hideBanner()
                refreshNotesListPreservingEditorCaret()
            case .renamedAndSaved(_, let newURL):
                directoryWatcher?.setActiveFileURL(newURL)
                hideBanner()
                refreshNotesListPreservingEditorCaret()
            case .conflictForked(let conflictURL):
                directoryWatcher?.setActiveFileURL(conflictURL)
                showBanner("External sync update detected — your edits were safely preserved in \(conflictURL.lastPathComponent)", isError: false)
                refreshNotesListPreservingEditorCaret()
            }
        } catch {
            _ = folderController.writeEmergencySnapshot(for: currentSession)
            showBanner("NOT SAVED — Unable to write to notes folder (emergency recovery backup kept locally).", isError: true)
        }
    }

    private func flushCurrentSession(freezeFilename: Bool) {
        saveDebounceWorkItem?.cancel()
        autoSlugWorkItem?.cancel()
        do {
            let outcome = try folderController.saveSession(
                currentSession,
                allowAutoSlugRename: !currentSession.isFilenameFrozen
            )
            if case .saved(let url) = outcome {
                directoryWatcher?.setActiveFileURL(url)
            } else if case .renamedAndSaved(_, let url) = outcome {
                directoryWatcher?.setActiveFileURL(url)
            } else if case .conflictForked(let url) = outcome {
                directoryWatcher?.setActiveFileURL(url)
                showBanner("External sync update detected — your edits were safely preserved in \(url.lastPathComponent)", isError: false)
            }
        } catch {
            _ = folderController.writeEmergencySnapshot(for: currentSession)
            showBanner("NOT SAVED — Unable to write to notes folder (emergency recovery backup kept locally).", isError: true)
        }
        if freezeFilename {
            currentSession.freezeFilenameForFutureSessions()
        }
    }

    // MARK: - Master Search Box & Table Views

    func controlTextDidChange(_ obj: Notification) {
        refreshNotesList(synchronous: false)
    }

    /// Gate 20 & WCAG 2.2 AA Keyboard Ergonomics on Master Search Box:
    /// - `Esc`: clears active query immediately, or returns focus to editor body when already empty.
    /// - `Return`: opens the top matching slip and places focus directly in the note body.
    /// - `Down Arrow`: moves keyboard selection into the filtered chronological notes list.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === masterSearchField else { return false }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if !masterSearchField.stringValue.isEmpty {
                masterSearchField.stringValue = ""
                refreshNotesList(synchronous: true)
            } else {
                mainWindow.makeFirstResponder(editorTextView)
            }
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            refreshNotesList(synchronous: true)
            if !visibleNotes.isEmpty {
                notesTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                mainWindow.makeFirstResponder(editorTextView)
            }
            return true
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            refreshNotesList(synchronous: true)
            if !visibleNotes.isEmpty {
                notesTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                mainWindow.makeFirstResponder(notesTableView)
            }
            return true
        }
        return false
    }

    private func syncSidebarSelectionToCurrentSession() {
        guard let table = notesTableView else { return }
        isProgrammaticTableSelection = true
        defer { isProgrammaticTableSelection = false }
        if let activeURL = currentSession.fileURL?.standardizedFileURL,
           let idx = visibleNotes.firstIndex(where: { $0.url.standardizedFileURL == activeURL }) {
            table.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
    }

    private func refreshNotesList(synchronous: Bool = false, preserveEditorCaret: Bool = false) {
        let q = masterSearchField?.stringValue ?? ""
        let counter = searchCounter
        let generation = counter.next()

        if synchronous {
            let wasEditorFocused = preserveEditorCaret && (mainWindow?.firstResponder === editorTextView)
            let savedSelection = editorTextView?.selectedRange() ?? NSRange(location: 0, length: 0)
            visibleNotes = folderController.listNotes(matchingQuery: q)
            notesTableView?.reloadData()
            syncSidebarSelectionToCurrentSession()
            if wasEditorFocused {
                mainWindow.makeFirstResponder(editorTextView)
                editorTextView.setSelectedRange(savedSelection)
            }
            return
        }

        let controller = folderController!
        searchQueue.async { [weak self] in
            let results = controller.listNotes(matchingQuery: q) {
                !counter.isCurrent(generation)
            }
            guard counter.isCurrent(generation) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, counter.isCurrent(generation) else { return }
                let wasEditorFocused = preserveEditorCaret && (self.mainWindow?.firstResponder === self.editorTextView)
                let savedSelection = self.editorTextView?.selectedRange() ?? NSRange(location: 0, length: 0)
                self.visibleNotes = results
                self.notesTableView?.reloadData()
                self.syncSidebarSelectionToCurrentSession()
                if wasEditorFocused {
                    self.mainWindow.makeFirstResponder(self.editorTextView)
                    self.editorTextView.setSelectedRange(savedSelection)
                }
            }
        }
    }

    private func refreshNotesListPreservingEditorCaret() {
        refreshNotesList(synchronous: false, preserveEditorCaret: true)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === snapshotsTableView {
            return availableSnapshots.count
        }
        return visibleNotes.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView === snapshotsTableView {
            guard availableSnapshots.indices.contains(row) else { return nil }
            let snap = availableSnapshots[row]
            let formatter = ISO8601DateFormatter()
            let label = "\(snap.noteBucketName) — \(formatter.string(from: snap.capturedAt))"
            return makeMonospaceCell(in: tableView, id: "SnapCell", text: label)
        }
        guard visibleNotes.indices.contains(row) else { return nil }
        return makeMonospaceCell(in: tableView, id: "SlipCell", text: visibleNotes[row].relativePath)
    }

    private func makeMonospaceCell(in tableView: NSTableView, id: String, text: String) -> NSTableCellView {
        let itemID = NSUserInterfaceItemIdentifier(id)
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: itemID, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = itemID
            let tf = NSTextField(labelWithString: "")
            tf.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            tf.lineBreakMode = .byTruncatingTail
            tf.translatesAutoresizingMaskIntoConstraints = false
            tf.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            tf.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            cell.addSubview(tf)
            cell.textField = tf
            NSLayoutConstraint.activate([
                tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        cell.textField?.stringValue = text
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if let table = notification.object as? NSTableView, table === snapshotsTableView {
            updateSnapshotPreview()
            return
        }
        if isProgrammaticTableSelection {
            return
        }
        let row = notesTableView.selectedRow
        guard visibleNotes.indices.contains(row) else { return }
        let selected = visibleNotes[row]
        if selected.url.standardizedFileURL == currentSession.fileURL?.standardizedFileURL {
            return
        }

        flushCurrentSession(freezeFilename: true)
        do {
            let readRes = try folderController.readNoteResultCoordinated(at: selected.url)
            currentSession = ActiveNoteSession(
                existingURL: selected.url,
                content: readRes.text,
                isNonUTF8Legacy: !readRes.isValidUTF8,
                rawDiskSHA256: readRes.rawSHA256
            )
            directoryWatcher?.setActiveFileURL(selected.url)
            if !readRes.isValidUTF8 {
                showBanner("Legacy non-UTF-8 encoding detected — original file stays untouched; edits save as a UTF-8 copy.", isError: false)
            } else {
                hideBanner()
            }

            isProgrammaticBufferLoad = true
            editorTextView.string = readRes.text
            editorTextView.applyTwoPrimitiveStyling()
            isProgrammaticBufferLoad = false
        } catch {
            showBanner("Unable to read selected slip from the notes folder.", isError: true)
        }
    }
}
