// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import TockslipCore
import UniformTypeIdentifiers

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
final class TockslipApplicationDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSToolbarDelegate, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate {
    private static let bookmarkDefaultsKey = "TockslipSelectedFolderBookmarkV1"
    private static let darkModeDefaultsKey = "TockslipDarkModeOverrideV1"
    private static let mainToolbarIdentifier = NSToolbar.Identifier("TockslipMainToolbar")
    private static let toggleSidebarToolbarItemIdentifier = NSToolbarItem.Identifier("TockslipToggleSidebar")
    private var darkModeMenuItem: NSMenuItem?
    private var hideMarkdownSyntaxMenuItem: NSMenuItem?
    private var launchAtLoginMenuItem: NSMenuItem?
    private var lineNumbersMenuItem: NSMenuItem?
    private var wordCharStatusBarMenuItem: NSMenuItem?
    private var settingsMenuRef: NSMenu?
    private var toggleSidebarMenuItem: NSMenuItem?
    private var toggleSidebarToolbarItem: NSToolbarItem?
    private let sidebarStateStore = SidebarStateStore()
    private let statusBarPreferenceStore = StatusBarPreferenceStore()
    private let lineNumberPreferenceStore = LineNumberPreferenceStore()
    private let launchAtLoginController = LaunchAtLoginController()
    private let markdownSyntaxPreferenceStore = MarkdownSyntaxPreferenceStore()
    private var editorScrollView: NSScrollView!
    private var editorLineNumberRulerView: LineNumberRulerView!
    private var findReplaceBar: NSView!
    private var findReplaceDivider: NSView!
    private var findInputField: NSTextField!
    private var replaceInputField: NSTextField!
    private var findMatchCountLabel: NSTextField!
    private var findPreviousButton: TockslipMonochromeButton!
    private var findNextButton: TockslipMonochromeButton!
    private var findCaseSensitiveButton: TockslipMonochromeButton!
    private var findCloseButton: TockslipMonochromeButton!
    private var replaceOneButton: TockslipMonochromeButton!
    private var replaceAllButton: TockslipMonochromeButton!
    private var editorScrollTopToBannerConstraint: NSLayoutConstraint!
    private var editorScrollTopToFindBarConstraint: NSLayoutConstraint!
    private var isFindCaseSensitive: Bool = false
    private var currentFindMatches: [NSRange] = []
    private var sidebarStatusBarContainer: NSView!
    private var sidebarStatusBarDivider: NSView!
    private var sidebarStatusBarLabel: NSTextField!
    private var tableScrollBottomToStatusBarConstraint: NSLayoutConstraint!
    private var tableScrollBottomToSidebarConstraint: NSLayoutConstraint!

    private var mainWindow: NSWindow!
    private var mainSplitView: TockslipResizableSplitView!
    private var helpWindow: NSWindow?
    private var featuresGuideWindow: NSWindow?
    private var shortcutKeysGuideWindow: NSWindow?
    private var shortcutKeysGuideTextView: InertPlainTextView?
    private var shortcutSettingsWindow: NSWindow?
    private var shortcutSettingsTableView: NSTableView?
    private var shortcutSettingsStatusLabel: NSTextField?
    private var tagsWindow: NSWindow?
    private var tagsTextView: InertPlainTextView?
    private var tagsSaveButton: TockslipMonochromeButton?
    private var tagsStatusLabel: NSTextField?
    private var tagsActionBar: NSView?
    private var tagsActionBarDivider: NSView?
    private var popoutNoteWindows: [URL: NotePopoutWindowController] = [:]
    private var snapshotsWindow: NSWindow?
    private var snapshotsTableView: NSTableView?
    private var snapshotPreviewView: InertPlainTextView?
    private var masterSearchField: NSSearchField!
    private var createNewNoteButton: TockslipMonochromeButton!
    private var foldersButton: TockslipMonochromeButton!
    private var pinnedButton: TockslipMonochromeButton!
    private var tagsButton: TockslipMonochromeButton!
    private var notesTableView: NSTableView!
    private var notesContextMenu: NSMenu!
    private var editorTextView: InertPlainTextView!
    private var conflictBannerLabel: NSTextField!

    private let shortcutStore = ShortcutKeyStore()
    private let pinnedNotesStore = PinnedNotesStore()
    private var showingPinnedOnly = false
    private var menuItemsByAction: [TockslipShortcutAction: NSMenuItem] = [:]
    private var recordingShortcutAction: TockslipShortcutAction?
    private var shortcutKeyMonitor: Any?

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
        if let split = mainSplitView {
            sidebarStateStore.isSidebarCollapsed = split.isLeadingCollapsed
        }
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
                updateLiveWordAndCharacterCount()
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

        createNewNoteButton = TockslipMonochromeButton(
            title: "Create New Note",
            target: self,
            action: #selector(handleCreateNewNoteButtonClick(_:))
        )
        createNewNoteButton.translatesAutoresizingMaskIntoConstraints = false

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

        foldersButton = TockslipMonochromeButton(
            title: "Folders",
            target: self,
            action: #selector(handleOpenNotesFolderInFinder(_:))
        )
        foldersButton.translatesAutoresizingMaskIntoConstraints = false

        pinnedButton = TockslipMonochromeButton(
            title: "Pinned",
            target: self,
            action: #selector(handleTogglePinnedView(_:))
        )
        pinnedButton.translatesAutoresizingMaskIntoConstraints = false

        tagsButton = TockslipMonochromeButton(
            title: "Tags",
            target: self,
            action: #selector(handleOpenTagsWindow(_:))
        )
        tagsButton.translatesAutoresizingMaskIntoConstraints = false

        notesTableView = NSTableView()
        notesTableView.headerView = nil
        notesTableView.rowHeight = 28
        notesTableView.style = .plain
        notesTableView.backgroundColor = TockslipMonochromePalette.background
        notesTableView.focusRingType = .none
        notesTableView.allowsMultipleSelection = true
        notesTableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SlipColumn"))
        col.title = "Slips"
        col.minWidth = 120
        col.width = 276
        col.resizingMask = .autoresizingMask
        notesTableView.addTableColumn(col)
        notesTableView.dataSource = self
        notesTableView.delegate = self
        notesContextMenu = NSMenu(title: "Note Actions")
        notesContextMenu.delegate = self
        notesTableView.menu = notesContextMenu
        notesTableView.setAccessibilityLabel("Chronological Notes List")

        let tableScroll = NSScrollView()
        tableScroll.documentView = notesTableView
        tableScroll.hasVerticalScroller = true
        tableScroll.drawsBackground = true
        tableScroll.backgroundColor = TockslipMonochromePalette.background
        tableScroll.translatesAutoresizingMaskIntoConstraints = false

        sidebarStatusBarContainer = NSView()
        sidebarStatusBarContainer.wantsLayer = true
        sidebarStatusBarContainer.translatesAutoresizingMaskIntoConstraints = false

        sidebarStatusBarDivider = NSView()
        sidebarStatusBarDivider.wantsLayer = true
        sidebarStatusBarDivider.translatesAutoresizingMaskIntoConstraints = false

        sidebarStatusBarLabel = NSTextField(labelWithString: NoteStatsCounter.formattedStatusText(for: ""))
        sidebarStatusBarLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        sidebarStatusBarLabel.textColor = TockslipMonochromePalette.foreground
        sidebarStatusBarLabel.alignment = .left
        sidebarStatusBarLabel.lineBreakMode = .byTruncatingTail
        sidebarStatusBarLabel.translatesAutoresizingMaskIntoConstraints = false
        sidebarStatusBarLabel.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        sidebarStatusBarLabel.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        sidebarStatusBarLabel.setAccessibilityLabel("Word and Character Count")

        sidebarStatusBarContainer.addSubview(sidebarStatusBarDivider)
        sidebarStatusBarContainer.addSubview(sidebarStatusBarLabel)

        sidebarContainer.addSubview(createNewNoteButton)
        sidebarContainer.addSubview(masterSearchField)
        sidebarContainer.addSubview(foldersButton)
        sidebarContainer.addSubview(pinnedButton)
        sidebarContainer.addSubview(tagsButton)
        sidebarContainer.addSubview(tableScroll)
        sidebarContainer.addSubview(sidebarStatusBarContainer)

        tableScrollBottomToStatusBarConstraint = tableScroll.bottomAnchor.constraint(equalTo: sidebarStatusBarContainer.topAnchor)
        tableScrollBottomToSidebarConstraint = tableScroll.bottomAnchor.constraint(equalTo: sidebarContainer.bottomAnchor)

        // Leave 6 pt trailing clearance before the right ledge so the vertical scrollbar
        // never intercepts hover or click-drag events on the 12 pt split-view divider handle.
        NSLayoutConstraint.activate([
            masterSearchField.topAnchor.constraint(equalTo: sidebarContainer.topAnchor, constant: 12),
            masterSearchField.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 12),
            masterSearchField.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -12),
            masterSearchField.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

            createNewNoteButton.topAnchor.constraint(equalTo: masterSearchField.bottomAnchor, constant: 8),
            createNewNoteButton.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 12),
            createNewNoteButton.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -12),
            createNewNoteButton.heightAnchor.constraint(equalToConstant: 32),

            foldersButton.topAnchor.constraint(equalTo: createNewNoteButton.bottomAnchor, constant: 8),
            foldersButton.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 12),
            foldersButton.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -12),
            foldersButton.heightAnchor.constraint(equalToConstant: 32),

            pinnedButton.topAnchor.constraint(equalTo: foldersButton.bottomAnchor, constant: 8),
            pinnedButton.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 12),
            pinnedButton.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -12),
            pinnedButton.heightAnchor.constraint(equalToConstant: 32),

            tagsButton.topAnchor.constraint(equalTo: pinnedButton.bottomAnchor, constant: 8),
            tagsButton.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 12),
            tagsButton.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -12),
            tagsButton.heightAnchor.constraint(equalToConstant: 32),

            tableScroll.topAnchor.constraint(equalTo: tagsButton.bottomAnchor, constant: 10),
            tableScroll.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
            tableScroll.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -6),

            sidebarStatusBarContainer.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
            sidebarStatusBarContainer.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor),
            sidebarStatusBarContainer.bottomAnchor.constraint(equalTo: sidebarContainer.bottomAnchor),
            sidebarStatusBarContainer.heightAnchor.constraint(equalToConstant: 26),

            sidebarStatusBarDivider.topAnchor.constraint(equalTo: sidebarStatusBarContainer.topAnchor),
            sidebarStatusBarDivider.leadingAnchor.constraint(equalTo: sidebarStatusBarContainer.leadingAnchor),
            sidebarStatusBarDivider.trailingAnchor.constraint(equalTo: sidebarStatusBarContainer.trailingAnchor),
            sidebarStatusBarDivider.heightAnchor.constraint(equalToConstant: 1),

            sidebarStatusBarLabel.leadingAnchor.constraint(equalTo: sidebarStatusBarContainer.leadingAnchor, constant: 12),
            sidebarStatusBarLabel.trailingAnchor.constraint(equalTo: sidebarStatusBarContainer.trailingAnchor, constant: -12),
            sidebarStatusBarLabel.centerYAnchor.constraint(equalTo: sidebarStatusBarContainer.centerYAnchor)
        ])
        applyStatusBarVisibility()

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
        editorTextView.hideMarkdownSyntax = markdownSyntaxPreferenceStore.isMarkdownSyntaxHidden
        editorTextView.isVerticallyResizable = true
        editorTextView.isHorizontallyResizable = false
        editorTextView.autoresizingMask = [.width]
        editorTextView.onEscapeFocusExit = { [weak self] in
            guard let self else { return }
            if let bar = self.findReplaceBar, !bar.isHidden {
                self.handleCloseFindAndReplace(nil)
                return
            }
            if self.mainSplitView.isLeadingCollapsed {
                self.mainSplitView.toggleLeadingSidebar()
                self.syncSidebarToggleUIState()
            }
            self.mainWindow.makeFirstResponder(self.masterSearchField)
        }

        let editorScroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 739, height: 650))
        editorScroll.hasVerticalScroller = true
        editorScroll.drawsBackground = true
        editorScroll.backgroundColor = TockslipMonochromePalette.background
        editorScroll.translatesAutoresizingMaskIntoConstraints = false
        editorTextView.configureForScrollView(editorScroll)
        editorScrollView = editorScroll
        editorLineNumberRulerView = LineNumberRulerView(scrollView: editorScroll, textView: editorTextView)
        editorScroll.verticalRulerView = editorLineNumberRulerView
        editorScroll.hasVerticalRuler = true
        applyLineNumbersVisibility()

        findReplaceBar = NSView()
        findReplaceBar.wantsLayer = true
        findReplaceBar.isHidden = true
        findReplaceBar.translatesAutoresizingMaskIntoConstraints = false

        findReplaceDivider = NSView()
        findReplaceDivider.wantsLayer = true
        findReplaceDivider.translatesAutoresizingMaskIntoConstraints = false

        findInputField = NSTextField()
        findInputField.placeholderString = "Find in current slip"
        findInputField.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        findInputField.isBordered = false
        findInputField.drawsBackground = true
        findInputField.focusRingType = .none
        findInputField.wantsLayer = true
        findInputField.layer?.cornerRadius = 6
        findInputField.layer?.borderWidth = 1
        findInputField.delegate = self
        findInputField.translatesAutoresizingMaskIntoConstraints = false
        findInputField.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        findInputField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        findInputField.setAccessibilityLabel("Find Text")

        replaceInputField = NSTextField()
        replaceInputField.placeholderString = "Replace with"
        replaceInputField.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        replaceInputField.isBordered = false
        replaceInputField.drawsBackground = true
        replaceInputField.focusRingType = .none
        replaceInputField.wantsLayer = true
        replaceInputField.layer?.cornerRadius = 6
        replaceInputField.layer?.borderWidth = 1
        replaceInputField.delegate = self
        replaceInputField.translatesAutoresizingMaskIntoConstraints = false
        replaceInputField.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        replaceInputField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        replaceInputField.setAccessibilityLabel("Replace Text")

        findMatchCountLabel = NSTextField(labelWithString: "0 of 0")
        findMatchCountLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        findMatchCountLabel.textColor = TockslipMonochromePalette.foreground
        findMatchCountLabel.alignment = .right
        findMatchCountLabel.translatesAutoresizingMaskIntoConstraints = false

        findPreviousButton = TockslipMonochromeButton(title: "Prev", target: self, action: #selector(handleFindPreviousMatch(_:)))
        findPreviousButton.translatesAutoresizingMaskIntoConstraints = false
        findNextButton = TockslipMonochromeButton(title: "Next", target: self, action: #selector(handleFindNextMatch(_:)))
        findNextButton.translatesAutoresizingMaskIntoConstraints = false
        findCaseSensitiveButton = TockslipMonochromeButton(title: "Aa", target: self, action: #selector(handleToggleFindCaseSensitive(_:)))
        findCaseSensitiveButton.translatesAutoresizingMaskIntoConstraints = false
        findCaseSensitiveButton.toolTip = "Match Case"
        findCloseButton = TockslipMonochromeButton(title: "Done", target: self, action: #selector(handleCloseFindAndReplace(_:)))
        findCloseButton.translatesAutoresizingMaskIntoConstraints = false

        replaceOneButton = TockslipMonochromeButton(title: "Replace", target: self, action: #selector(handleReplaceCurrentMatch(_:)))
        replaceOneButton.translatesAutoresizingMaskIntoConstraints = false
        replaceAllButton = TockslipMonochromeButton(title: "Replace All", target: self, action: #selector(handleReplaceAllMatches(_:)))
        replaceAllButton.translatesAutoresizingMaskIntoConstraints = false

        findReplaceBar.addSubview(findInputField)
        findReplaceBar.addSubview(findMatchCountLabel)
        findReplaceBar.addSubview(findPreviousButton)
        findReplaceBar.addSubview(findNextButton)
        findReplaceBar.addSubview(findCaseSensitiveButton)
        findReplaceBar.addSubview(findCloseButton)
        findReplaceBar.addSubview(replaceInputField)
        findReplaceBar.addSubview(replaceOneButton)
        findReplaceBar.addSubview(replaceAllButton)
        findReplaceBar.addSubview(findReplaceDivider)

        editorContainer.addSubview(conflictBannerLabel)
        editorContainer.addSubview(findReplaceBar)
        editorContainer.addSubview(editorScroll)

        editorScrollTopToBannerConstraint = editorScroll.topAnchor.constraint(equalTo: conflictBannerLabel.bottomAnchor, constant: 4)
        editorScrollTopToFindBarConstraint = editorScroll.topAnchor.constraint(equalTo: findReplaceBar.bottomAnchor)

        NSLayoutConstraint.activate([
            conflictBannerLabel.topAnchor.constraint(equalTo: editorContainer.topAnchor, constant: 6),
            conflictBannerLabel.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor, constant: 24),
            conflictBannerLabel.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor, constant: -24),

            findReplaceBar.topAnchor.constraint(equalTo: conflictBannerLabel.bottomAnchor, constant: 4),
            findReplaceBar.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            findReplaceBar.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor),
            findReplaceBar.heightAnchor.constraint(equalToConstant: 86),

            findInputField.topAnchor.constraint(equalTo: findReplaceBar.topAnchor, constant: 8),
            findInputField.leadingAnchor.constraint(equalTo: findReplaceBar.leadingAnchor, constant: 16),
            findInputField.heightAnchor.constraint(equalToConstant: 28),

            findMatchCountLabel.leadingAnchor.constraint(equalTo: findInputField.trailingAnchor, constant: 8),
            findMatchCountLabel.centerYAnchor.constraint(equalTo: findInputField.centerYAnchor),
            findMatchCountLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 56),

            findPreviousButton.leadingAnchor.constraint(equalTo: findMatchCountLabel.trailingAnchor, constant: 8),
            findPreviousButton.centerYAnchor.constraint(equalTo: findInputField.centerYAnchor),
            findPreviousButton.widthAnchor.constraint(equalToConstant: 54),
            findPreviousButton.heightAnchor.constraint(equalToConstant: 28),

            findNextButton.leadingAnchor.constraint(equalTo: findPreviousButton.trailingAnchor, constant: 6),
            findNextButton.centerYAnchor.constraint(equalTo: findInputField.centerYAnchor),
            findNextButton.widthAnchor.constraint(equalToConstant: 54),
            findNextButton.heightAnchor.constraint(equalToConstant: 28),

            findCaseSensitiveButton.leadingAnchor.constraint(equalTo: findNextButton.trailingAnchor, constant: 6),
            findCaseSensitiveButton.centerYAnchor.constraint(equalTo: findInputField.centerYAnchor),
            findCaseSensitiveButton.widthAnchor.constraint(equalToConstant: 46),
            findCaseSensitiveButton.heightAnchor.constraint(equalToConstant: 28),

            findCloseButton.leadingAnchor.constraint(equalTo: findCaseSensitiveButton.trailingAnchor, constant: 6),
            findCloseButton.trailingAnchor.constraint(equalTo: findReplaceBar.trailingAnchor, constant: -16),
            findCloseButton.centerYAnchor.constraint(equalTo: findInputField.centerYAnchor),
            findCloseButton.widthAnchor.constraint(equalToConstant: 60),
            findCloseButton.heightAnchor.constraint(equalToConstant: 28),

            replaceInputField.topAnchor.constraint(equalTo: findInputField.bottomAnchor, constant: 8),
            replaceInputField.leadingAnchor.constraint(equalTo: findReplaceBar.leadingAnchor, constant: 16),
            replaceInputField.heightAnchor.constraint(equalToConstant: 28),

            replaceOneButton.leadingAnchor.constraint(equalTo: replaceInputField.trailingAnchor, constant: 8),
            replaceOneButton.centerYAnchor.constraint(equalTo: replaceInputField.centerYAnchor),
            replaceOneButton.widthAnchor.constraint(equalToConstant: 82),
            replaceOneButton.heightAnchor.constraint(equalToConstant: 28),

            replaceAllButton.leadingAnchor.constraint(equalTo: replaceOneButton.trailingAnchor, constant: 6),
            replaceAllButton.trailingAnchor.constraint(equalTo: findReplaceBar.trailingAnchor, constant: -16),
            replaceAllButton.centerYAnchor.constraint(equalTo: replaceInputField.centerYAnchor),
            replaceAllButton.widthAnchor.constraint(equalToConstant: 104),
            replaceAllButton.heightAnchor.constraint(equalToConstant: 28),

            findReplaceDivider.leadingAnchor.constraint(equalTo: findReplaceBar.leadingAnchor),
            findReplaceDivider.trailingAnchor.constraint(equalTo: findReplaceBar.trailingAnchor),
            findReplaceDivider.bottomAnchor.constraint(equalTo: findReplaceBar.bottomAnchor),
            findReplaceDivider.heightAnchor.constraint(equalToConstant: 1),

            editorScrollTopToBannerConstraint,
            editorScroll.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            editorScroll.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor),
            editorScroll.bottomAnchor.constraint(equalTo: editorContainer.bottomAnchor)
        ])

        mainWindow.contentView = mainSplitView
        mainSplitView.configurePanes(
            leading: sidebarContainer,
            trailing: editorContainer,
            initialLeadingWidth: 300,
            initialCollapsed: sidebarStateStore.isSidebarCollapsed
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
        item.toolTip = "Hide Sidebar"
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

    private func registerMenuItem(
        for shortcutAction: TockslipShortcutAction,
        title: String,
        action: Selector?,
        tag: Int = 0
    ) -> NSMenuItem {
        // Vanilla installation default: zero shortcut keys assigned (`keyEquivalent: ""`, `modifierMask: []`).
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.keyEquivalentModifierMask = []
        item.tag = tag
        menuItemsByAction[shortcutAction] = item
        return item
    }

    private func applyShortcutBindingsToMenu() {
        for (shortcutAction, item) in menuItemsByAction {
            if let binding = shortcutStore.binding(for: shortcutAction) {
                item.keyEquivalent = binding.keyEquivalent
                item.keyEquivalentModifierMask = binding.modifierFlags
            } else {
                item.keyEquivalent = ""
                item.keyEquivalentModifierMask = []
            }
        }
        syncSidebarToggleUIState()
        refreshShortcutKeysGuideIfOpen()
    }

    private func buildMainMenu() {
        menuItemsByAction.removeAll()
        let mainMenu = NSMenu()

        // App Menu (pinned leftmost by macOS as "Tockslip")
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(registerMenuItem(
            for: .aboutTockslip,
            title: "About Tockslip",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:))
        ))
        appMenu.addItem(.separator())
        appMenu.addItem(registerMenuItem(
            for: .quitTockslip,
            title: "Quit Tockslip",
            action: #selector(NSApplication.terminate(_:))
        ))
        appMenuItem.submenu = appMenu

        // Edit & Search Menu
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(registerMenuItem(for: .undo, title: "Undo", action: Selector(("undo:"))))
        editMenu.addItem(registerMenuItem(for: .redo, title: "Redo", action: Selector(("redo:"))))
        editMenu.addItem(.separator())
        editMenu.addItem(registerMenuItem(for: .cut, title: "Cut", action: #selector(NSText.cut(_:))))
        editMenu.addItem(registerMenuItem(for: .copy, title: "Copy", action: #selector(NSText.copy(_:))))
        editMenu.addItem(registerMenuItem(for: .pastePlainText, title: "Paste Plain Text", action: #selector(NSText.paste(_:))))
        editMenu.addItem(registerMenuItem(for: .selectAll, title: "Select All", action: #selector(NSText.selectAll(_:))))
        editMenu.addItem(.separator())

        editMenu.addItem(registerMenuItem(
            for: .findInCurrentSlip,
            title: "Find in Current Slip…",
            action: #selector(handleShowFindAndReplace(_:))
        ))
        editMenu.addItem(registerMenuItem(
            for: .masterBooleanSearchAllSlips,
            title: "Master Boolean Search All Slips…",
            action: #selector(handleFocusMasterSearch(_:))
        ))

        // File Menu
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(registerMenuItem(for: .newUniqueSlip, title: "New Unique Slip", action: #selector(handleNewSlipCommand(_:))))
        fileMenu.addItem(registerMenuItem(for: .selectNotesFolder, title: "Select Notes Folder…", action: #selector(handleSelectFolderCommand(_:))))
        fileMenu.addItem(registerMenuItem(for: .renameCurrentSlipSlug, title: "Rename Current Slip Slug…", action: #selector(handleManualRenameCommand(_:))))
        fileMenu.addItem(registerMenuItem(for: .browseLocalRecoverySnapshots, title: "Browse Local Recovery Snapshots…", action: #selector(handleOpenSnapshotsBrowser(_:))))
        fileMenu.addItem(.separator())
        fileMenu.addItem(registerMenuItem(for: .closeWindow, title: "Close Window", action: #selector(NSWindow.performClose(_:))))
        fileMenu.addItem(.separator())
        fileMenu.addItem(registerMenuItem(for: .moveSlipToTrash, title: "Move Slip to Trash", action: #selector(handleMoveToTrashCommand(_:))))

        // Help Menu (Static Zero-PII Typed Search Operator Catalog + Features & Usage Guide + Alphabetical Shortcut Keys Guide)
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(registerMenuItem(
            for: .searchOperatorsReference,
            title: "Search Operators & Commands Reference",
            action: #selector(handleOpenHelpReference(_:))
        ))
        helpMenu.addItem(.separator())
        helpMenu.addItem(registerMenuItem(
            for: .featuresAndUsageGuide,
            title: "Features & Usage Guide",
            action: #selector(handleOpenFeaturesGuide(_:))
        ))
        helpMenu.addItem(.separator())
        helpMenu.addItem(registerMenuItem(
            for: .shortcutKeysGuide,
            title: "Shortcut Keys",
            action: #selector(handleOpenShortcutKeysGuide(_:))
        ))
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

        // Settings Menu (Top-level on same menu bar row as Help)
        let settingsMenu = NSMenu(title: "Settings")
        settingsMenu.delegate = self
        settingsMenuRef = settingsMenu
        let hideMarkdownSyntaxItem = registerMenuItem(
            for: .toggleHideMarkdownSyntax,
            title: "Hide Markdown Syntax",
            action: #selector(handleToggleHideMarkdownSyntax(_:))
        )
        hideMarkdownSyntaxItem.state = markdownSyntaxPreferenceStore.isMarkdownSyntaxHidden ? .on : .off
        hideMarkdownSyntaxMenuItem = hideMarkdownSyntaxItem
        settingsMenu.addItem(hideMarkdownSyntaxItem)
        let launchAtLoginItem = registerMenuItem(
            for: .toggleLaunchAtLogin,
            title: "Launch At Login",
            action: #selector(handleToggleLaunchAtLogin(_:))
        )
        launchAtLoginItem.state = launchAtLoginController.isEnabled ? .on : .off
        launchAtLoginMenuItem = launchAtLoginItem
        settingsMenu.addItem(launchAtLoginItem)
        let switchLightDarkItem = registerMenuItem(
            for: .switchLightDarkModes,
            title: "Switch Light/Dark modes",
            action: #selector(handleToggleDarkMode(_:))
        )
        darkModeMenuItem = switchLightDarkItem
        settingsMenu.addItem(switchLightDarkItem)
        settingsMenu.addItem(.separator())
        settingsMenu.addItem(registerMenuItem(
            for: .shortcutKeysSettings,
            title: "Shortcut Keys…",
            action: #selector(handleOpenShortcutKeysSettings(_:))
        ))
        let lineNumbersItem = registerMenuItem(
            for: .toggleLineNumbers,
            title: "Line Numbers",
            action: #selector(handleToggleLineNumbers(_:))
        )
        lineNumbersItem.state = lineNumberPreferenceStore.isLineNumbersVisible ? .on : .off
        lineNumbersMenuItem = lineNumbersItem
        settingsMenu.addItem(lineNumbersItem)
        let statusBarItem = registerMenuItem(
            for: .toggleWordAndCharacterCountStatusBar,
            title: "Word & Character Count Status Bar",
            action: #selector(handleToggleWordCharStatusBar(_:))
        )
        statusBarItem.state = statusBarPreferenceStore.isStatusBarVisible ? .on : .off
        wordCharStatusBarMenuItem = statusBarItem
        settingsMenu.addItem(statusBarItem)

        // View Menu (WCAG 2.2 AA SF Mono Font Zoom + Sidebar Toggle & Reset)
        let viewMenu = NSMenu(title: "View")
        let toggleSidebarItem = registerMenuItem(
            for: .toggleNotesSidebar,
            title: "Hide Notes Sidebar",
            action: #selector(handleToggleSidebar(_:))
        )
        toggleSidebarMenuItem = toggleSidebarItem
        viewMenu.addItem(toggleSidebarItem)

        viewMenu.addItem(registerMenuItem(for: .resetSidebarWidth, title: "Reset Sidebar Width", action: #selector(handleResetSidebarWidth(_:))))
        viewMenu.addItem(.separator())
        viewMenu.addItem(registerMenuItem(for: .zoomInFont, title: "Zoom In Font", action: #selector(handleZoomInFont(_:))))
        viewMenu.addItem(registerMenuItem(for: .zoomOutFont, title: "Zoom Out Font", action: #selector(handleZoomOutFont(_:))))
        viewMenu.addItem(registerMenuItem(for: .actualFontSize, title: "Actual Font Size", action: #selector(handleResetFontZoom(_:))))

        // Window Menu
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(registerMenuItem(
            for: .openNoteInNewWindow,
            title: "Open Note in New Window",
            action: #selector(handleOpenActiveNoteInNewWindow(_:))
        ))

        // Sort all nested items alphabetically inside every dropdown menu and submenu
        TockslipMenuSorter.sortRecursively(appMenu)
        let topLevelMenus = [editMenu, fileMenu, helpMenu, settingsMenu, viewMenu, windowMenu].sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        for menu in topLevelMenus {
            TockslipMenuSorter.sortRecursively(menu)
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            mainMenu.addItem(item)
        }

        NSApp.mainMenu = mainMenu
        NSApp.helpMenu = helpMenu
        applyShortcutBindingsToMenu()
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

    @objc private func handleCreateNewNoteButtonClick(_ sender: Any?) {
        createNewNoteButton?.flashClickedTick()
        handleNewSlipCommand(sender)
    }

    @objc private func handleOpenNotesFolderInFinder(_ sender: Any?) {
        foldersButton?.flashClickedTick()
        let folderURL = folderController.rootFolderURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folderURL.path, isDirectory: &isDir), isDir.boolValue else {
            showBanner("Notes folder is currently unavailable. Use File → Select Notes Folder… to reconnect.", isError: true)
            return
        }
        hideBanner()
        if !NSWorkspace.shared.open(folderURL) {
            NSWorkspace.shared.activateFileViewerSelecting([folderURL])
        }
    }

    @objc private func handleTogglePinnedView(_ sender: Any?) {
        showingPinnedOnly.toggle()
        pinnedButton?.setTickActive(showingPinnedOnly)
        if showingPinnedOnly {
            tagsButton?.setTickActive(false)
        }
        refreshNotesList(synchronous: true)
    }

    @objc private func handleOpenTagsWindow(_ sender: Any?) {
        if showingPinnedOnly {
            showingPinnedOnly = false
            pinnedButton?.setTickActive(false)
            refreshNotesList(synchronous: true)
        }
        tagsButton?.setTickActive(true)
        let hashtags = VaultTagsIndex.collectAlphabeticalHashtags(in: folderController)
        let content = VaultTagsIndex.formattedReadOnlyTagsText(hashtags: hashtags)

        if let existing = tagsWindow, let textView = tagsTextView {
            textView.string = content
            textView.applyTwoPrimitiveStyling()
            tagsStatusLabel?.stringValue = ""
            refreshMonochromeChrome(isDark: isEffectiveDarkAppearance())
            existing.makeKeyAndOrderFront(nil)
            textView.scrollToBeginningOfDocument(nil)
            return
        }

        let tagsRect = NSRect(x: 0, y: 0, width: 460, height: 560)
        let win = NSWindow(
            contentRect: tagsRect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentMinSize = NSSize(width: 340, height: 300)
        win.backgroundColor = TockslipMonochromePalette.background
        win.center()
        win.title = "Tockslip — Tags"

        let container = NSView(frame: tagsRect)
        container.wantsLayer = true
        container.autoresizingMask = [.width, .height]

        let actionBar = NSView()
        actionBar.wantsLayer = true
        actionBar.translatesAutoresizingMaskIntoConstraints = false

        let saveButton = TockslipMonochromeButton(
            title: "Save",
            target: self,
            action: #selector(handleSaveTagsMarkdown(_:))
        )
        saveButton.translatesAutoresizingMaskIntoConstraints = false
        saveButton.setAccessibilityLabel("Save Tags as Markdown Note")

        let statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        statusLabel.textColor = TockslipMonochromePalette.foreground
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)

        let divider = NSView()
        divider.wantsLayer = true
        divider.translatesAutoresizingMaskIntoConstraints = false

        actionBar.addSubview(saveButton)
        actionBar.addSubview(statusLabel)
        actionBar.addSubview(divider)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 512))
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let textView = InertPlainTextView()
        textView.isEditable = false
        textView.setAccessibilityLabel("Alphabetical Hashtags Index")
        textView.string = content
        textView.applyTwoPrimitiveStyling()
        textView.configureForScrollView(scroll)

        container.addSubview(actionBar)
        container.addSubview(scroll)

        NSLayoutConstraint.activate([
            actionBar.topAnchor.constraint(equalTo: container.topAnchor),
            actionBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            actionBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            actionBar.heightAnchor.constraint(equalToConstant: 48),

            saveButton.leadingAnchor.constraint(equalTo: actionBar.leadingAnchor, constant: 12),
            saveButton.centerYAnchor.constraint(equalTo: actionBar.centerYAnchor),
            saveButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 96),
            saveButton.heightAnchor.constraint(equalToConstant: 32),

            statusLabel.leadingAnchor.constraint(equalTo: saveButton.trailingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: actionBar.trailingAnchor, constant: -12),
            statusLabel.centerYAnchor.constraint(equalTo: actionBar.centerYAnchor),

            divider.leadingAnchor.constraint(equalTo: actionBar.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: actionBar.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: actionBar.bottomAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),

            scroll.topAnchor.constraint(equalTo: actionBar.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        win.contentView = container
        tagsWindow = win
        tagsTextView = textView
        tagsSaveButton = saveButton
        tagsStatusLabel = statusLabel
        tagsActionBar = actionBar
        tagsActionBarDivider = divider

        refreshMonochromeChrome(isDark: isEffectiveDarkAppearance())
        win.makeKeyAndOrderFront(nil)
        textView.scrollToBeginningOfDocument(nil)
    }

    @objc private func handleSaveTagsMarkdown(_ sender: Any?) {
        tagsSaveButton?.flashClickedTick()
        let content = tagsTextView?.string ?? VaultTagsIndex.formattedReadOnlyTagsText(
            hashtags: VaultTagsIndex.collectAlphabeticalHashtags(in: folderController)
        )

        let panel = NSSavePanel()
        panel.title = "Save Tags as Markdown Note"
        panel.prompt = "Save"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = VaultTagsIndex.defaultExportFilename()
        panel.directoryURL = folderController.rootFolderURL
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]

        let completeSave: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK, let targetURL = panel.url else { return }
            do {
                let accessed = targetURL.startAccessingSecurityScopedResource()
                defer {
                    if accessed {
                        targetURL.stopAccessingSecurityScopedResource()
                    }
                }
                let savedURL = try VaultTagsIndex.saveTagsMarkdown(content, to: targetURL)
                self.tagsStatusLabel?.stringValue = "Saved \(savedURL.lastPathComponent)"
                if VaultFolderController.isStandardizedItem(savedURL, insideDirectory: self.folderController.rootFolderURL) {
                    self.refreshNotesList(synchronous: false, preserveEditorCaret: true)
                }
            } catch {
                self.tagsStatusLabel?.stringValue = "Unable to save Markdown file."
            }
        }

        if let hostWindow = tagsWindow {
            panel.beginSheetModal(for: hostWindow, completionHandler: completeSave)
        } else {
            completeSave(panel.runModal())
        }
    }

    private var contextMenuTargetEntries: [VaultNoteEntry] = []

    private func selectedSidebarEntries(includingClickedRow clickedRow: Int? = nil) -> [VaultNoteEntry] {
        let selected = notesTableView.selectedRowIndexes
        if let row = clickedRow, visibleNotes.indices.contains(row) {
            if selected.contains(row) && selected.count > 1 {
                return selected.compactMap { visibleNotes.indices.contains($0) ? visibleNotes[$0] : nil }
            }
            return [visibleNotes[row]]
        }
        return selected.compactMap { visibleNotes.indices.contains($0) ? visibleNotes[$0] : nil }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === notesContextMenu else { return }
        menu.removeAllItems()
        let clickedRow = notesTableView.clickedRow
        let targets = selectedSidebarEntries(includingClickedRow: clickedRow)
        contextMenuTargetEntries = targets
        guard !targets.isEmpty else { return }

        let count = targets.count
        let vaultRoot = folderController.rootFolderURL
        let anyUnpinned = targets.contains { !pinnedNotesStore.isPinned(relativePath: $0.relativePath, inVaultRoot: vaultRoot) }
        let anyPinned = targets.contains { pinnedNotesStore.isPinned(relativePath: $0.relativePath, inVaultRoot: vaultRoot) }

        let openItem = NSMenuItem(
            title: count > 1 ? "Open \(count) Notes in New Windows" : "Open Note in New Window",
            action: #selector(handleContextOpenNotesInNewWindows(_:)),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        if anyUnpinned {
            let pinItem = NSMenuItem(
                title: count > 1 ? "Pin \(count) Notes" : "Pin Note",
                action: #selector(handleContextPinNotes(_:)),
                keyEquivalent: ""
            )
            pinItem.target = self
            menu.addItem(pinItem)
        }

        if anyPinned || showingPinnedOnly {
            let moveItem = NSMenuItem(
                title: count > 1 ? "Move \(count) Notes…" : "Move…",
                action: #selector(handleContextMovePinnedNotes(_:)),
                keyEquivalent: ""
            )
            moveItem.target = self
            menu.addItem(moveItem)
        }

        if anyPinned {
            let unpinItem = NSMenuItem(
                title: count > 1 ? "Unpin \(count) Notes" : "Unpin Note",
                action: #selector(handleContextUnpinNotes(_:)),
                keyEquivalent: ""
            )
            unpinItem.target = self
            menu.addItem(unpinItem)
        }

        let trashItem = NSMenuItem(
            title: count > 1 ? "Move \(count) Notes to Trash" : "Move Slip to Trash",
            action: #selector(handleContextTrashNotes(_:)),
            keyEquivalent: ""
        )
        trashItem.target = self
        menu.addItem(trashItem)

        // Keep context menu items sorted strictly alphabetically
        TockslipMenuSorter.sortRecursively(menu)
    }

    @objc private func handleOpenActiveNoteInNewWindow(_ sender: Any?) {
        flushCurrentSession(freezeFilename: true)
        let selected = selectedSidebarEntries()
        if !selected.isEmpty {
            for entry in selected {
                openNoteInNewWindow(at: entry.url)
            }
            return
        }
        if let activeURL = currentSession.fileURL {
            openNoteInNewWindow(at: activeURL)
            return
        }
        showBanner("Select or save a note first to open it in a new window.", isError: false)
    }

    @objc private func handleContextMovePinnedNotes(_ sender: NSMenuItem) {
        let targets = contextMenuTargetEntries
        guard !targets.isEmpty else { return }

        let panel = NSOpenPanel()
        panel.title = targets.count > 1 ? "Move \(targets.count) Notes to Folder" : "Move Note to Folder"
        panel.prompt = "Move Here"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folderController.rootFolderURL

        let handleMove: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK, let destinationDir = panel.url else { return }
            let vaultRoot = self.folderController.rootFolderURL.standardizedFileURL
            let activeURLBeforeFlush = self.currentSession.fileURL?.standardizedFileURL

            var sourceURLByEntryPath: [String: URL] = [:]
            for entry in targets {
                let std = entry.url.standardizedFileURL
                var sourceURL = std
                if std == activeURLBeforeFlush {
                    self.flushCurrentSession(freezeFilename: true)
                    if let flushedURL = self.currentSession.fileURL?.standardizedFileURL {
                        sourceURL = flushedURL
                    }
                }
                if let popout = self.popoutNoteWindows.removeValue(forKey: std) {
                    popout.window.close()
                }
                sourceURLByEntryPath[entry.relativePath] = sourceURL
            }

            let accessed = destinationDir.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    destinationDir.stopAccessingSecurityScopedResource()
                }
            }

            let report: VaultFolderController.MoveNotesReport
            do {
                report = try self.folderController.moveNotesReportingFailures(
                    targets.compactMap { sourceURLByEntryPath[$0.relativePath] },
                    toDestinationDirectory: destinationDir
                )
            } catch {
                self.refreshNotesList(synchronous: true)
                self.showBanner("Unable to move note(s) to \(destinationDir.lastPathComponent): \(error.localizedDescription)", isError: true)
                return
            }

            let movedBySource = Dictionary(
                report.moved.map { ($0.sourceURL.standardizedFileURL, $0.destinationURL.standardizedFileURL) },
                uniquingKeysWith: { first, _ in first }
            )
            let canonicalVaultPrefix = vaultRoot.resolvingSymlinksInPath().path + "/"

            var pathsToUnpin: [String] = []
            for entry in targets {
                guard let sourceURL = sourceURLByEntryPath[entry.relativePath],
                      let newURL = movedBySource[sourceURL] else { continue }
                let newPath = newURL.resolvingSymlinksInPath().path
                if newPath.hasPrefix(canonicalVaultPrefix) {
                    let newRel = String(newPath.dropFirst(canonicalVaultPrefix.count))
                    self.pinnedNotesStore.updatePath(from: entry.relativePath, to: newRel, inVaultRoot: vaultRoot)
                } else {
                    pathsToUnpin.append(entry.relativePath)
                }
            }
            if !pathsToUnpin.isEmpty {
                self.pinnedNotesStore.unpinMany(relativePaths: pathsToUnpin, inVaultRoot: vaultRoot)
            }

            if let activeNow = self.currentSession.fileURL?.standardizedFileURL, movedBySource[activeNow] != nil {
                self.startNewEmptySlipSession()
            }
            self.refreshNotesList(synchronous: true)

            let movedCount = report.moved.count
            let failedCount = report.failures.count
            let movedNoun = movedCount == 1 ? "note" : "notes"
            if failedCount > 0 {
                let failedNoun = failedCount == 1 ? "note" : "notes"
                let reason = report.failures.first?.error.localizedDescription ?? ""
                self.showBanner(
                    "Moved \(movedCount) \(movedNoun) to \(destinationDir.lastPathComponent); \(failedCount) \(failedNoun) could not be moved and stayed in place. \(reason)",
                    isError: true
                )
            } else if movedCount > 0 {
                self.showBanner("Moved \(movedCount) \(movedNoun) to \(destinationDir.lastPathComponent).", isError: false)
            } else {
                self.showBanner("Selected note(s) are already in \(destinationDir.lastPathComponent).", isError: false)
            }
        }

        if let hostWindow = mainWindow {
            panel.beginSheetModal(for: hostWindow, completionHandler: handleMove)
        } else {
            handleMove(panel.runModal())
        }
    }

    @objc private func handleContextOpenNotesInNewWindows(_ sender: NSMenuItem) {
        let targets = contextMenuTargetEntries
        guard !targets.isEmpty else { return }
        for entry in targets {
            if entry.url.standardizedFileURL == currentSession.fileURL?.standardizedFileURL {
                flushCurrentSession(freezeFilename: true)
            }
            openNoteInNewWindow(at: entry.url)
        }
    }

    @objc private func handleContextPinNotes(_ sender: NSMenuItem) {
        let paths = contextMenuTargetEntries.map(\.relativePath)
        guard !paths.isEmpty else { return }
        pinnedNotesStore.pinMany(relativePaths: paths, inVaultRoot: folderController.rootFolderURL)
        refreshNotesList(synchronous: true, preserveEditorCaret: true)
    }

    @objc private func handleContextUnpinNotes(_ sender: NSMenuItem) {
        let paths = contextMenuTargetEntries.map(\.relativePath)
        guard !paths.isEmpty else { return }
        pinnedNotesStore.unpinMany(relativePaths: paths, inVaultRoot: folderController.rootFolderURL)
        refreshNotesList(synchronous: true, preserveEditorCaret: true)
    }

    @objc private func handleContextTrashNotes(_ sender: NSMenuItem) {
        let targets = contextMenuTargetEntries.map { (url: $0.url, relativePath: $0.relativePath) }
        guard !targets.isEmpty else { return }
        trashNotes(targets)
    }

    private func trashNotes(_ targets: [(url: URL, relativePath: String)]) {
        guard !targets.isEmpty else { return }
        if targets.count > 1 {
            let alert = NSAlert()
            alert.messageText = "Move \(targets.count) Notes to Trash?"
            alert.informativeText = "All \(targets.count) selected notes will be moved to macOS System Trash."
            alert.addButton(withTitle: "Move to Trash")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        let activeStdURL = currentSession.fileURL?.standardizedFileURL
        var trashedActive = false
        var trashedPaths: [String] = []
        var failedCount = 0

        for entry in targets {
            let stdURL = entry.url.standardizedFileURL
            if let popout = popoutNoteWindows[stdURL] {
                popout.window.close()
            }
            do {
                _ = try folderController.moveNoteToSystemTrash(at: entry.url)
                trashedPaths.append(entry.relativePath)
                if stdURL == activeStdURL {
                    trashedActive = true
                }
            } catch {
                failedCount += 1
            }
        }

        if !trashedPaths.isEmpty {
            pinnedNotesStore.unpinMany(relativePaths: trashedPaths, inVaultRoot: folderController.rootFolderURL)
        }
        refreshNotesList(synchronous: true)
        if trashedActive {
            startNewEmptySlipSession()
        }
        if failedCount > 0 {
            showBanner("NOT TRASHED — Unable to move \(failedCount) note(s) to System Trash.", isError: true)
        }
    }

    private func openNoteInNewWindow(at url: URL) {
        let key = url.standardizedFileURL
        if let existing = popoutNoteWindows[key] {
            existing.window.makeKeyAndOrderFront(nil)
            return
        }
        do {
            let readRes = try folderController.readNoteResultCoordinated(at: url)
            let controller = NotePopoutWindowController(
                fileURL: url,
                initialContent: readRes.text,
                isNonUTF8Legacy: !readRes.isValidUTF8,
                rawDiskSHA256: readRes.rawSHA256,
                folderController: folderController,
                onSaved: { [weak self] savedURL, updatedText in
                    guard let self else { return }
                    if savedURL.standardizedFileURL == self.currentSession.fileURL?.standardizedFileURL {
                        self.isProgrammaticBufferLoad = true
                        self.editorTextView.string = updatedText
                        self.editorTextView.applyTwoPrimitiveStyling()
                        self.isProgrammaticBufferLoad = false
                        self.updateLiveWordAndCharacterCount()
                    }
                    self.refreshNotesList(synchronous: false, preserveEditorCaret: true)
                },
                onClose: { [weak self] closedURL in
                    self?.popoutNoteWindows.removeValue(forKey: closedURL.standardizedFileURL)
                }
            )
            popoutNoteWindows[key] = controller
            controller.applyMarkdownSyntaxVisibility(hidden: markdownSyntaxPreferenceStore.isMarkdownSyntaxHidden)
            controller.applyMonochromeStyle(isDark: isEffectiveDarkAppearance())
            controller.window.makeKeyAndOrderFront(nil)
            hideBanner()
        } catch {
            showBanner("Unable to open note in a new window.", isError: true)
        }
    }

    @objc private func handleContextPinNote(_ sender: NSMenuItem) {
        guard visibleNotes.indices.contains(sender.tag) else { return }
        let entry = visibleNotes[sender.tag]
        pinnedNotesStore.pin(relativePath: entry.relativePath, inVaultRoot: folderController.rootFolderURL)
        refreshNotesList(synchronous: true, preserveEditorCaret: true)
    }

    @objc private func handleContextUnpinNote(_ sender: NSMenuItem) {
        guard visibleNotes.indices.contains(sender.tag) else { return }
        let entry = visibleNotes[sender.tag]
        pinnedNotesStore.unpin(relativePath: entry.relativePath, inVaultRoot: folderController.rootFolderURL)
        refreshNotesList(synchronous: true, preserveEditorCaret: true)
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
        sidebarStateStore.isSidebarCollapsed = collapsed
        toggleSidebarMenuItem?.title = collapsed ? "Show Notes Sidebar" : "Hide Notes Sidebar"
        if let parentMenu = toggleSidebarMenuItem?.menu {
            TockslipMenuSorter.sortRecursively(parentMenu)
        }
        let baseTip = collapsed ? "Show Sidebar" : "Hide Sidebar"
        if let shortcut = shortcutStore.binding(for: .toggleNotesSidebar)?.displayString {
            toggleSidebarToolbarItem?.toolTip = "\(baseTip) (\(shortcut))"
        } else {
            toggleSidebarToolbarItem?.toolTip = baseTip
        }
    }

    @objc private func handleResetSidebarWidth(_ sender: Any?) {
        mainSplitView?.resetSidebarWidth()
        syncSidebarToggleUIState()
    }

    @objc private func handleZoomInFont(_ sender: Any?) {
        editorTextView.zoomInFont()
        editorLineNumberRulerView?.refreshLineNumbers()
    }

    @objc private func handleZoomOutFont(_ sender: Any?) {
        editorTextView.zoomOutFont()
        editorLineNumberRulerView?.refreshLineNumbers()
    }

    @objc private func handleResetFontZoom(_ sender: Any?) {
        editorTextView.resetFontZoom()
        editorLineNumberRulerView?.refreshLineNumbers()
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

    func menuWillOpen(_ menu: NSMenu) {
        if menu === settingsMenuRef {
            syncLaunchAtLoginMenuState()
        }
    }

    @objc private func handleToggleHideMarkdownSyntax(_ sender: Any?) {
        markdownSyntaxPreferenceStore.isMarkdownSyntaxHidden.toggle()
        applyMarkdownSyntaxVisibility()
    }

    private func applyMarkdownSyntaxVisibility() {
        let hidden = markdownSyntaxPreferenceStore.isMarkdownSyntaxHidden
        hideMarkdownSyntaxMenuItem?.state = hidden ? .on : .off
        if let editor = editorTextView {
            let sel = editor.selectedRange()
            editor.hideMarkdownSyntax = hidden
            editor.applyTwoPrimitiveStyling()
            editor.setSelectedRange(sel)
        }
        for popout in popoutNoteWindows.values {
            popout.applyMarkdownSyntaxVisibility(hidden: hidden)
        }
        editorLineNumberRulerView?.refreshLineNumbers()
    }

    @objc private func handleToggleLaunchAtLogin(_ sender: Any?) {
        let result = launchAtLoginController.toggle()
        syncLaunchAtLoginMenuState()
        switch result {
        case .enabled, .disabled:
            hideBanner()
        case .requiresApproval:
            showBanner("Launch At Login requires approval in macOS System Settings → General → Login Items.", isError: false)
        case .failed(let message):
            showBanner("Unable to update Launch At Login: \(message)", isError: true)
        }
    }

    private func syncLaunchAtLoginMenuState() {
        launchAtLoginMenuItem?.state = launchAtLoginController.isEnabled ? .on : .off
    }

    @objc private func handleToggleLineNumbers(_ sender: Any?) {
        lineNumberPreferenceStore.isLineNumbersVisible.toggle()
        applyLineNumbersVisibility()
    }

    private func applyLineNumbersVisibility() {
        let visible = lineNumberPreferenceStore.isLineNumbersVisible
        lineNumbersMenuItem?.state = visible ? .on : .off
        editorScrollView?.rulersVisible = visible
        if visible {
            editorLineNumberRulerView?.refreshLineNumbers()
        }
    }

    @objc private func handleToggleWordCharStatusBar(_ sender: Any?) {
        statusBarPreferenceStore.isStatusBarVisible.toggle()
        applyStatusBarVisibility()
    }

    private func applyStatusBarVisibility() {
        let visible = statusBarPreferenceStore.isStatusBarVisible
        wordCharStatusBarMenuItem?.state = visible ? .on : .off
        sidebarStatusBarContainer?.isHidden = !visible
        tableScrollBottomToStatusBarConstraint?.isActive = visible
        tableScrollBottomToSidebarConstraint?.isActive = !visible
        if visible {
            updateLiveWordAndCharacterCount()
        }
    }

    @objc private func handleShowFindAndReplace(_ sender: Any?) {
        if !mainWindow.isVisible {
            mainWindow.makeKeyAndOrderFront(nil)
        }
        // Pre-populate Find field with currently selected single-line text if any.
        let sel = editorTextView.selectedRange()
        let nsText = editorTextView.string as NSString
        if sel.length > 0, NSMaxRange(sel) <= nsText.length {
            let selectedText = nsText.substring(with: sel)
            if !selectedText.contains("\n") && !selectedText.contains("\r") {
                findInputField.stringValue = selectedText
            }
        }
        findReplaceBar.isHidden = false
        editorScrollTopToBannerConstraint.isActive = false
        editorScrollTopToFindBarConstraint.isActive = true
        refreshMonochromeChrome(isDark: isEffectiveDarkAppearance())
        updateFindMatches(selectNearest: true)
        mainWindow.makeFirstResponder(findInputField)
        findInputField.selectText(nil)
    }

    @objc private func handleCloseFindAndReplace(_ sender: Any?) {
        findCloseButton?.flashClickedTick()
        findReplaceBar.isHidden = true
        editorScrollTopToFindBarConstraint.isActive = false
        editorScrollTopToBannerConstraint.isActive = true
        mainWindow.makeFirstResponder(editorTextView)
    }

    @objc private func handleToggleFindCaseSensitive(_ sender: Any?) {
        isFindCaseSensitive.toggle()
        findCaseSensitiveButton?.setTickActive(isFindCaseSensitive)
        updateFindMatches(selectNearest: true)
    }

    @objc private func handleFindNextMatch(_ sender: Any?) {
        findNextButton?.flashClickedTick()
        let query = findInputField.stringValue
        currentFindMatches = NoteFindReplaceEngine.matchRanges(
            of: query,
            in: editorTextView.string,
            caseSensitive: isFindCaseSensitive
        )
        guard let idx = NoteFindReplaceEngine.nextMatchIndex(in: currentFindMatches, afterSelection: editorTextView.selectedRange()) else {
            findMatchCountLabel.stringValue = "0 of 0"
            return
        }
        selectFindMatch(at: idx)
    }

    @objc private func handleFindPreviousMatch(_ sender: Any?) {
        findPreviousButton?.flashClickedTick()
        let query = findInputField.stringValue
        currentFindMatches = NoteFindReplaceEngine.matchRanges(
            of: query,
            in: editorTextView.string,
            caseSensitive: isFindCaseSensitive
        )
        guard let idx = NoteFindReplaceEngine.previousMatchIndex(in: currentFindMatches, beforeSelection: editorTextView.selectedRange()) else {
            findMatchCountLabel.stringValue = "0 of 0"
            return
        }
        selectFindMatch(at: idx)
    }

    @objc private func handleReplaceCurrentMatch(_ sender: Any?) {
        replaceOneButton?.flashClickedTick()
        let query = findInputField.stringValue
        guard !query.isEmpty else { return }
        let replacement = replaceInputField.stringValue
        let currentSel = editorTextView.selectedRange()

        if !NoteFindReplaceEngine.selectionMatchesQuery(currentSel, query: query, in: editorTextView.string, caseSensitive: isFindCaseSensitive) {
            handleFindNextMatch(nil)
            return
        }

        if editorTextView.shouldChangeText(in: currentSel, replacementString: replacement) {
            editorTextView.replaceCharacters(in: currentSel, with: replacement)
            editorTextView.didChangeText()
            let afterReplacement = NSRange(location: currentSel.location + (replacement as NSString).length, length: 0)
            editorTextView.setSelectedRange(afterReplacement)
            updateFindMatches(selectNearest: true)
        }
    }

    @objc private func handleReplaceAllMatches(_ sender: Any?) {
        replaceAllButton?.flashClickedTick()
        let query = findInputField.stringValue
        guard !query.isEmpty else { return }
        let replacement = replaceInputField.stringValue
        let currentText = editorTextView.string
        let result = NoteFindReplaceEngine.replacingAll(
            of: query,
            with: replacement,
            in: currentText,
            caseSensitive: isFindCaseSensitive
        )
        guard result.replacedCount > 0 else {
            findMatchCountLabel.stringValue = "0 of 0"
            return
        }

        let fullRange = NSRange(location: 0, length: (currentText as NSString).length)
        if editorTextView.shouldChangeText(in: fullRange, replacementString: result.updatedText) {
            editorTextView.replaceCharacters(in: fullRange, with: result.updatedText)
            editorTextView.didChangeText()
            currentFindMatches = NoteFindReplaceEngine.matchRanges(
                of: query,
                in: editorTextView.string,
                caseSensitive: isFindCaseSensitive
            )
            findMatchCountLabel.stringValue = "Replaced \(result.replacedCount)"
        }
    }

    private func updateFindMatches(selectNearest: Bool) {
        guard let findField = findInputField, let countLabel = findMatchCountLabel else { return }
        let query = findField.stringValue
        currentFindMatches = NoteFindReplaceEngine.matchRanges(
            of: query,
            in: editorTextView.string,
            caseSensitive: isFindCaseSensitive
        )
        guard !currentFindMatches.isEmpty else {
            countLabel.stringValue = "0 of 0"
            return
        }
        let sel = editorTextView.selectedRange()
        if let exactIdx = currentFindMatches.firstIndex(of: sel) {
            countLabel.stringValue = "\(exactIdx + 1) of \(currentFindMatches.count)"
            return
        }
        if selectNearest {
            let anchor = NSRange(location: sel.location, length: 0)
            if let idx = NoteFindReplaceEngine.nextMatchIndex(in: currentFindMatches, afterSelection: anchor) {
                selectFindMatch(at: idx)
            }
        } else {
            countLabel.stringValue = "0 of \(currentFindMatches.count)"
        }
    }

    private func selectFindMatch(at index: Int) {
        guard currentFindMatches.indices.contains(index) else { return }
        let range = currentFindMatches[index]
        editorTextView.setSelectedRange(range)
        editorTextView.scrollRangeToVisible(range)
        editorTextView.showFindIndicator(for: range)
        findMatchCountLabel.stringValue = "\(index + 1) of \(currentFindMatches.count)"
    }

    private func updateLiveWordAndCharacterCount() {
        editorLineNumberRulerView?.refreshLineNumbers()
        if let bar = findReplaceBar, !bar.isHidden {
            updateFindMatches(selectNearest: false)
        }
        guard let label = sidebarStatusBarLabel else { return }
        let text = editorTextView?.string ?? ""
        label.stringValue = NoteStatsCounter.formattedStatusText(for: text)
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
        sidebarStatusBarContainer?.layer?.backgroundColor = bgCG
        sidebarStatusBarDivider?.layer?.backgroundColor = outlineCG
        sidebarStatusBarLabel?.textColor = isDark ? .white : .black
        editorLineNumberRulerView?.applyMonochromeStyle(isDark: isDark)
        findReplaceBar?.layer?.backgroundColor = bgCG
        findReplaceDivider?.layer?.backgroundColor = outlineCG
        findMatchCountLabel?.textColor = isDark ? .white : .black
        for field in [findInputField, replaceInputField].compactMap({ $0 }) {
            field.backgroundColor = isDark ? .black : .white
            field.textColor = isDark ? .white : .black
            field.layer?.backgroundColor = bgCG
            field.layer?.borderColor = outlineCG
        }
        findPreviousButton?.applyMonochromeStyle(isDark: isDark)
        findNextButton?.applyMonochromeStyle(isDark: isDark)
        findCaseSensitiveButton?.applyMonochromeStyle(isDark: isDark)
        findCloseButton?.applyMonochromeStyle(isDark: isDark)
        replaceOneButton?.applyMonochromeStyle(isDark: isDark)
        replaceAllButton?.applyMonochromeStyle(isDark: isDark)
        createNewNoteButton?.applyMonochromeStyle(isDark: isDark)
        foldersButton?.applyMonochromeStyle(isDark: isDark)
        pinnedButton?.applyMonochromeStyle(isDark: isDark)
        tagsButton?.applyMonochromeStyle(isDark: isDark)
        tagsWindow?.backgroundColor = isDark ? .black : .white
        tagsWindow?.contentView?.layer?.backgroundColor = bgCG
        tagsActionBar?.layer?.backgroundColor = bgCG
        tagsActionBarDivider?.layer?.backgroundColor = outlineCG
        tagsSaveButton?.applyMonochromeStyle(isDark: isDark)
        tagsStatusLabel?.textColor = isDark ? .white : .black
        tagsTextView?.applyTwoPrimitiveStyling()
        for popout in popoutNoteWindows.values {
            popout.applyMonochromeStyle(isDark: isDark)
        }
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
        updateLiveWordAndCharacterCount()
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
        let selected = selectedSidebarEntries()
        if selected.count > 1 {
            trashNotes(selected.map { (url: $0.url, relativePath: $0.relativePath) })
            return
        }
        guard let url = currentSession.fileURL else {
            if let only = selected.first {
                trashNotes([(url: only.url, relativePath: only.relativePath)])
            } else {
                startNewEmptySlipSession()
            }
            return
        }
        let rel = selected.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL })?.relativePath ?? url.lastPathComponent
        trashNotes([(url: url, relativePath: rel)])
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
            updateLiveWordAndCharacterCount()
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

    @objc private func handleOpenShortcutKeysGuide(_ sender: Any?) {
        if let existing = shortcutKeysGuideWindow {
            refreshShortcutKeysGuideIfOpen()
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let guideRect = NSRect(x: 0, y: 0, width: 760, height: 580)
        let win = NSWindow(
            contentRect: guideRect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.contentMinSize = NSSize(width: 520, height: 380)
        win.backgroundColor = TockslipMonochromePalette.background
        win.center()
        win.title = "Tockslip — Shortcut Keys"

        let scroll = NSScrollView(frame: guideRect)
        scroll.autoresizingMask = [.width, .height]

        let textView = InertPlainTextView()
        textView.isEditable = false
        textView.setAccessibilityLabel("Shortcut Keys Guide")
        textView.string = shortcutStore.formattedShortcutKeysGuideText()
        textView.applyTwoPrimitiveStyling()
        textView.configureForScrollView(scroll)

        win.contentView = scroll
        win.makeKeyAndOrderFront(nil)
        textView.scrollToBeginningOfDocument(nil)
        shortcutKeysGuideWindow = win
        shortcutKeysGuideTextView = textView
    }

    private func refreshShortcutKeysGuideIfOpen() {
        guard let textView = shortcutKeysGuideTextView else { return }
        textView.string = shortcutStore.formattedShortcutKeysGuideText()
        textView.applyTwoPrimitiveStyling()
    }

    @objc private func handleOpenShortcutKeysSettings(_ sender: Any?) {
        if let existing = shortcutSettingsWindow {
            stopShortcutRecording()
            shortcutSettingsTableView?.reloadData()
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let settingsRect = NSRect(x: 0, y: 0, width: 720, height: 560)
        let win = NSWindow(
            contentRect: settingsRect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentMinSize = NSSize(width: 560, height: 400)
        win.backgroundColor = TockslipMonochromePalette.background
        win.center()
        win.title = "Tockslip — Shortcut Keys Settings"

        let root = NSView(frame: settingsRect)
        root.wantsLayer = true

        let statusLabel = NSTextField(labelWithString: "Click Record on any function, then press a shortcut (e.g. ⌘N, ⌥⌘D). Press Esc to cancel. Vanilla default: no shortcuts assigned.")
        statusLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        statusLabel.textColor = TockslipMonochromePalette.foreground
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 2
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        shortcutSettingsStatusLabel = statusLabel

        let table = NSTableView()
        table.rowHeight = 32
        table.style = .plain
        table.backgroundColor = TockslipMonochromePalette.background
        table.focusRingType = .none
        table.allowsMultipleSelection = false
        table.usesAlternatingRowBackgroundColors = false

        let fnCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ShortcutFnCol"))
        fnCol.title = "App Element / Function (A–Z)"
        fnCol.width = 350
        fnCol.minWidth = 220
        fnCol.resizingMask = .autoresizingMask
        table.addTableColumn(fnCol)

        let keyCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ShortcutKeyCol"))
        keyCol.title = "Shortcut"
        keyCol.width = 130
        keyCol.minWidth = 90
        table.addTableColumn(keyCol)

        let recCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ShortcutRecordCol"))
        recCol.title = "Assign"
        recCol.width = 96
        recCol.minWidth = 84
        table.addTableColumn(recCol)

        let clearCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ShortcutClearCol"))
        clearCol.title = "Clear"
        clearCol.width = 80
        clearCol.minWidth = 68
        table.addTableColumn(clearCol)

        table.dataSource = self
        table.delegate = self
        shortcutSettingsTableView = table

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = TockslipMonochromePalette.background
        scroll.borderType = .lineBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let resetBtn = NSButton(title: "Reset All to Default (None)", target: self, action: #selector(handleResetAllShortcuts(_:)))
        resetBtn.translatesAutoresizingMaskIntoConstraints = false

        let doneBtn = NSButton(title: "Done", target: self, action: #selector(handleCloseShortcutSettings(_:)))
        doneBtn.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(statusLabel)
        root.addSubview(scroll)
        root.addSubview(resetBtn)
        root.addSubview(doneBtn)

        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            scroll.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: resetBtn.topAnchor, constant: -12),

            resetBtn.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            resetBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            doneBtn.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            doneBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])

        win.contentView = root
        win.makeKeyAndOrderFront(nil)
        shortcutSettingsWindow = win
        table.reloadData()
    }

    @objc private func handleRecordShortcutRow(_ sender: NSButton) {
        let actions = TockslipShortcutAction.allAlphabetical
        guard actions.indices.contains(sender.tag) else { return }
        let action = actions[sender.tag]
        if recordingShortcutAction == action {
            stopShortcutRecording()
            return
        }
        startShortcutRecording(for: action)
    }

    @objc private func handleClearShortcutRow(_ sender: NSButton) {
        let actions = TockslipShortcutAction.allAlphabetical
        guard actions.indices.contains(sender.tag) else { return }
        stopShortcutRecording()
        let action = actions[sender.tag]
        shortcutStore.setBinding(nil, for: action)
        applyShortcutBindingsToMenu()
        shortcutSettingsStatusLabel?.stringValue = "Cleared shortcut for \"\(action.displayName)\"."
        shortcutSettingsTableView?.reloadData()
    }

    @objc private func handleResetAllShortcuts(_ sender: Any?) {
        stopShortcutRecording()
        shortcutStore.resetAllToDefault()
        applyShortcutBindingsToMenu()
        shortcutSettingsStatusLabel?.stringValue = "All shortcut keys reset to vanilla default (no shortcuts assigned)."
        shortcutSettingsTableView?.reloadData()
    }

    @objc private func handleCloseShortcutSettings(_ sender: Any?) {
        stopShortcutRecording()
        shortcutSettingsWindow?.close()
    }

    private func startShortcutRecording(for action: TockslipShortcutAction) {
        stopShortcutRecording()
        recordingShortcutAction = action
        shortcutSettingsStatusLabel?.stringValue = "Press your new shortcut for \"\(action.displayName)\" (include ⌘, ⌥, or ⌃, or F1–F12). Press Esc to cancel."
        shortcutSettingsTableView?.reloadData()

        shortcutKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let isEscape = event.keyCode == 53
            let parsedBinding = ShortcutBinding.from(event: event)
            let consumed: Bool = MainActor.assumeIsolated {
                guard let self, let targetAction = self.recordingShortcutAction else { return false }
                if isEscape { // Escape cancels recording
                    self.stopShortcutRecording()
                    self.shortcutSettingsStatusLabel?.stringValue = "Cancelled recording shortcut for \"\(targetAction.displayName)\"."
                    return true
                }
                guard let binding = parsedBinding else {
                    NSSound.beep()
                    return true
                }
                let displaced = self.shortcutStore.setBinding(binding, for: targetAction)
                self.stopShortcutRecording()
                self.applyShortcutBindingsToMenu()
                if let displaced {
                    self.shortcutSettingsStatusLabel?.stringValue = "Assigned \(binding.displayString) to \"\(targetAction.displayName)\" (unassigned from \"\(displaced.displayName)\")."
                } else {
                    self.shortcutSettingsStatusLabel?.stringValue = "Assigned \(binding.displayString) to \"\(targetAction.displayName)\"."
                }
                self.shortcutSettingsTableView?.reloadData()
                return true
            }
            return consumed ? nil : event
        }
    }

    private func stopShortcutRecording() {
        if let monitor = shortcutKeyMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutKeyMonitor = nil
        }
        if recordingShortcutAction != nil {
            recordingShortcutAction = nil
            shortcutSettingsTableView?.reloadData()
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow {
            if win === shortcutSettingsWindow {
                stopShortcutRecording()
            } else if win === tagsWindow {
                tagsButton?.setTickActive(false)
            }
        }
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
        updateLiveWordAndCharacterCount()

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
                updateLiveWordAndCharacterCount()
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
        if let field = obj.object as? NSTextField {
            if field === findInputField {
                updateFindMatches(selectNearest: true)
                return
            }
            if field === replaceInputField {
                return
            }
        }
        refreshNotesList(synchronous: false)
    }

    /// Gate 20 & WCAG 2.2 AA Keyboard Ergonomics on Master Search Box & Find/Replace Bar:
    /// - `Esc`: clears active query immediately, or closes Find & Replace bar / returns focus to editor body.
    /// - `Return`: opens the top matching slip, or advances Find / triggers Replace.
    /// - `Down Arrow`: moves keyboard selection into the filtered chronological notes list.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if control === findInputField {
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                handleCloseFindAndReplace(nil)
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    handleFindPreviousMatch(nil)
                } else {
                    handleFindNextMatch(nil)
                }
                return true
            }
            return false
        }
        if control === replaceInputField {
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                handleCloseFindAndReplace(nil)
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                handleReplaceCurrentMatch(nil)
                return true
            }
            return false
        }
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
        // Preserve multi-selection when the user explicitly selected 2+ notes in the sidebar.
        if table.selectedRowIndexes.count > 1 {
            return
        }
        isProgrammaticTableSelection = true
        defer { isProgrammaticTableSelection = false }
        if let activeURL = currentSession.fileURL?.standardizedFileURL,
           let idx = visibleNotes.firstIndex(where: { $0.url.standardizedFileURL == activeURL }) {
            table.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
    }

    private func applySidebarFilter(_ entries: [VaultNoteEntry]) -> [VaultNoteEntry] {
        guard showingPinnedOnly else { return entries }
        return pinnedNotesStore.filterPinned(entries, inVaultRoot: folderController.rootFolderURL)
    }

    private func refreshNotesList(synchronous: Bool = false, preserveEditorCaret: Bool = false) {
        let q = masterSearchField?.stringValue ?? ""
        let counter = searchCounter
        let generation = counter.next()

        if synchronous {
            let wasEditorFocused = preserveEditorCaret && (mainWindow?.firstResponder === editorTextView)
            let savedSelection = editorTextView?.selectedRange() ?? NSRange(location: 0, length: 0)
            visibleNotes = applySidebarFilter(folderController.listNotes(matchingQuery: q))
            notesTableView?.reloadData()
            syncSidebarSelectionToCurrentSession()
            if wasEditorFocused && mainWindow?.firstResponder !== editorTextView {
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
                self.visibleNotes = self.applySidebarFilter(results)
                self.notesTableView?.reloadData()
                self.syncSidebarSelectionToCurrentSession()
                if wasEditorFocused && self.mainWindow?.firstResponder !== self.editorTextView {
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
        if tableView === shortcutSettingsTableView {
            return TockslipShortcutAction.allAlphabetical.count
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
        if tableView === shortcutSettingsTableView {
            let actions = TockslipShortcutAction.allAlphabetical
            guard actions.indices.contains(row) else { return nil }
            let action = actions[row]
            let colID = tableColumn?.identifier.rawValue ?? ""
            switch colID {
            case "ShortcutFnCol":
                return makeMonospaceCell(in: tableView, id: "ShortcutFnCell", text: "\(action.displayName)  [\(action.menuSection)]")
            case "ShortcutKeyCol":
                let text: String
                if recordingShortcutAction == action {
                    text = "Press keys…"
                } else {
                    text = shortcutStore.binding(for: action)?.displayString ?? "None"
                }
                return makeMonospaceCell(in: tableView, id: "ShortcutKeyCell", text: text)
            case "ShortcutRecordCol":
                let title = (recordingShortcutAction == action) ? "Cancel" : "Record…"
                return makeShortcutButtonCell(
                    in: tableView,
                    id: "ShortcutRecordBtnCell",
                    title: title,
                    tag: row,
                    action: #selector(handleRecordShortcutRow(_:)),
                    enabled: true
                )
            case "ShortcutClearCol":
                return makeShortcutButtonCell(
                    in: tableView,
                    id: "ShortcutClearBtnCell",
                    title: "Clear",
                    tag: row,
                    action: #selector(handleClearShortcutRow(_:)),
                    enabled: shortcutStore.binding(for: action) != nil
                )
            default:
                return nil
            }
        }
        guard visibleNotes.indices.contains(row) else { return nil }
        return makeMonospaceCell(in: tableView, id: "SlipCell", text: visibleNotes[row].relativePath)
    }

    private func makeShortcutButtonCell(
        in tableView: NSTableView,
        id: String,
        title: String,
        tag: Int,
        action: Selector,
        enabled: Bool
    ) -> NSTableCellView {
        let itemID = NSUserInterfaceItemIdentifier(id)
        let cell: NSTableCellView
        let button: NSButton
        if let reused = tableView.makeView(withIdentifier: itemID, owner: self) as? NSTableCellView,
           let existingBtn = reused.subviews.first as? NSButton {
            cell = reused
            button = existingBtn
        } else {
            cell = NSTableCellView()
            cell.identifier = itemID
            button = NSButton(title: title, target: self, action: action)
            button.controlSize = .small
            button.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(button)
            NSLayoutConstraint.activate([
                button.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                button.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        button.title = title
        button.tag = tag
        button.isEnabled = enabled
        return cell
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
        if let table = notification.object as? NSTableView, table === shortcutSettingsTableView {
            return
        }
        if isProgrammaticTableSelection {
            return
        }
        // When multi-selecting 2+ notes, keep the current editor buffer stable until a single note is selected.
        if notesTableView.selectedRowIndexes.count != 1 {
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
            updateLiveWordAndCharacterCount()
        } catch {
            showBanner("Unable to read selected slip from the notes folder.", isError: true)
        }
    }
}

/// Independent editable pop-out window for viewing and editing a Markdown slip side-by-side.
@MainActor
private final class NotePopoutWindowController: NSObject, NSWindowDelegate, NSTextViewDelegate {
    let window: NSWindow
    private let textView: InertPlainTextView
    private let folderController: VaultFolderController
    private var session: ActiveNoteSession
    private var saveWorkItem: DispatchWorkItem?
    private let onSaved: (URL, String) -> Void
    private let onClose: (URL) -> Void

    init(
        fileURL: URL,
        initialContent: String,
        isNonUTF8Legacy: Bool,
        rawDiskSHA256: String?,
        folderController: VaultFolderController,
        onSaved: @escaping (URL, String) -> Void,
        onClose: @escaping (URL) -> Void
    ) {
        self.folderController = folderController
        self.session = ActiveNoteSession(
            existingURL: fileURL,
            content: initialContent,
            isNonUTF8Legacy: isNonUTF8Legacy,
            rawDiskSHA256: rawDiskSHA256
        )
        self.onSaved = onSaved
        self.onClose = onClose

        let rect = NSRect(x: 0, y: 0, width: 680, height: 560)
        self.window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        self.window.isReleasedWhenClosed = false
        self.window.contentMinSize = NSSize(width: 420, height: 320)
        self.window.backgroundColor = TockslipMonochromePalette.background
        self.window.title = "Tockslip — \(fileURL.lastPathComponent)"
        self.window.center()

        let scroll = NSScrollView(frame: rect)
        scroll.autoresizingMask = [.width, .height]

        self.textView = InertPlainTextView()
        self.textView.isEditable = true
        self.textView.string = initialContent
        self.textView.applyTwoPrimitiveStyling()
        self.textView.configureForScrollView(scroll)

        super.init()
        self.window.delegate = self
        self.textView.delegate = self
        self.window.contentView = scroll
    }

    func applyMonochromeStyle(isDark: Bool) {
        window.backgroundColor = isDark ? .black : .white
        textView.applyTwoPrimitiveStyling()
    }

    func applyMarkdownSyntaxVisibility(hidden: Bool) {
        let sel = textView.selectedRange()
        textView.hideMarkdownSyntax = hidden
        textView.applyTwoPrimitiveStyling()
        textView.setSelectedRange(sel)
    }

    func textDidChange(_ notification: Notification) {
        session.buffer = textView.string
        session.isDirty = true
        textView.applyTwoPrimitiveStyling()
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.flushSave()
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func flushSave() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        guard session.isDirty else { return }
        do {
            let outcome = try folderController.saveSession(session, allowAutoSlugRename: false)
            switch outcome {
            case .saved(let url), .conflictForked(let url), .renamedAndSaved(_, let url):
                window.title = "Tockslip — \(url.lastPathComponent)"
                onSaved(url, session.buffer)
            case .adoptedExternalChange(let updatedText):
                textView.string = updatedText
                textView.applyTwoPrimitiveStyling()
            case .skippedExternalDeletion:
                window.title = "Tockslip — NOT SAVED"
            default:
                break
            }
        } catch {
            _ = folderController.writeEmergencySnapshot(for: session)
            window.title = "Tockslip — NOT SAVED"
        }
    }

    func windowWillClose(_ notification: Notification) {
        flushSave()
        if let url = session.fileURL {
            onClose(url)
        }
    }
}
