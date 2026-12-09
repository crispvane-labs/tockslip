// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
import TockslipCore

@main
@MainActor
final class TockslipApplicationDelegate: NSObject, NSApplicationDelegate, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate {
    private static let bookmarkDefaultsKey = "TockslipSelectedFolderBookmarkV1"

    private var mainWindow: NSWindow!
    private var helpWindow: NSWindow?
    private var masterSearchField: NSSearchField!
    private var notesTableView: NSTableView!
    private var editorTextView: InertPlainTextView!
    private var conflictBannerLabel: NSTextField!

    private var folderController: VaultFolderController!
    private var activeSecurityScopedURL: URL?
    private var visibleNotes: [VaultNoteEntry] = []
    private var currentSession = ActiveNoteSession()
    private var saveDebounceWorkItem: DispatchWorkItem?
    private var autoSlugWorkItem: DispatchWorkItem?
    private var isProgrammaticBufferLoad = false

    static func main() {
        let app = NSApplication.shared
        let delegate = TockslipApplicationDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let initialFolder = resolveInitialVaultFolder()
        folderController = VaultFolderController(rootFolderURL: initialFolder)

        buildMainMenu()
        buildMainWindow()
        refreshNotesList()

        // Launch directly into a fresh empty slip with the body caret blinking at Line 1, Col 0.
        startNewEmptySlipSession()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        flushCurrentSession(freezeFilename: true)
        activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
    }

    // MARK: - Vault Folder Resolution & Security-Scoped Bookmark Persistence

    private func resolveInitialVaultFolder() -> URL {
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
        mainWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        mainWindow.center()
        mainWindow.title = "Tockslip — \(folderController.rootFolderURL.lastPathComponent)"

        let splitView = NSSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.autoresizingMask = [.width, .height]

        // Left Pane: Master Search Box + Pure Chronological Notes Table (Zero Tags Button, Zero Counts)
        let sidebarContainer = NSView(frame: NSRect(x: 0, y: 0, width: 290, height: 680))

        masterSearchField = NSSearchField()
        masterSearchField.placeholderString = "Search (AND, OR, -, has:tag, -has:tag)"
        masterSearchField.delegate = self
        masterSearchField.translatesAutoresizingMaskIntoConstraints = false
        masterSearchField.setAccessibilityLabel("Master Boolean Search Box")

        notesTableView = NSTableView()
        notesTableView.headerView = nil
        notesTableView.rowHeight = 28
        notesTableView.style = .sourceList
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SlipColumn"))
        col.title = "Slips"
        notesTableView.addTableColumn(col)
        notesTableView.dataSource = self
        notesTableView.delegate = self

        let tableScroll = NSScrollView()
        tableScroll.documentView = notesTableView
        tableScroll.hasVerticalScroller = true
        tableScroll.translatesAutoresizingMaskIntoConstraints = false

        sidebarContainer.addSubview(masterSearchField)
        sidebarContainer.addSubview(tableScroll)

        NSLayoutConstraint.activate([
            masterSearchField.topAnchor.constraint(equalTo: sidebarContainer.topAnchor, constant: 12),
            masterSearchField.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 12),
            masterSearchField.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -12),
            masterSearchField.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

            tableScroll.topAnchor.constraint(equalTo: masterSearchField.bottomAnchor, constant: 10),
            tableScroll.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
            tableScroll.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor),
            tableScroll.bottomAnchor.constraint(equalTo: sidebarContainer.bottomAnchor)
        ])

        // Right Pane: Transient Conflict Alert (Hidden Unless Needed) + Inert 2-Primitive Editor
        let editorContainer = NSView(frame: NSRect(x: 0, y: 0, width: 750, height: 680))

        conflictBannerLabel = NSTextField(labelWithString: "")
        conflictBannerLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        conflictBannerLabel.textColor = .systemOrange
        conflictBannerLabel.isHidden = true
        conflictBannerLabel.translatesAutoresizingMaskIntoConstraints = false

        editorTextView = InertPlainTextView()
        editorTextView.delegate = self
        editorTextView.isVerticallyResizable = true
        editorTextView.isHorizontallyResizable = false
        editorTextView.autoresizingMask = [.width]
        editorTextView.onEscapeFocusExit = { [weak self] in
            guard let self else { return }
            self.mainWindow.makeFirstResponder(self.masterSearchField)
        }

        let editorScroll = NSScrollView()
        editorScroll.documentView = editorTextView
        editorScroll.hasVerticalScroller = true
        editorScroll.drawsBackground = true
        editorScroll.backgroundColor = .textBackgroundColor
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

        splitView.addSubview(sidebarContainer)
        splitView.addSubview(editorContainer)
        splitView.setPosition(290, ofDividerAt: 0)

        mainWindow.contentView = splitView
        mainWindow.makeKeyAndOrderFront(nil)
    }

    // MARK: - macOS Menu Bar + Offline Zero-PII `Help` Menu Operator Catalog (Gate 20)

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Tockslip", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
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
        fileMenu.addItem(.separator())
        let trashItem = NSMenuItem(
            title: "Move Slip to Trash",
            action: #selector(handleMoveToTrashCommand(_:)),
            keyEquivalent: String(UnicodeScalar(NSBackspaceCharacter)!)
        )
        trashItem.keyEquivalentModifierMask = [.command]
        fileMenu.addItem(trashItem)
        fileMenuItem.submenu = fileMenu

        // Edit & Search Menu (Cmd+F In-Note vs Cmd+Shift+F Master Search Box)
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

        // Help Menu (Static Zero-PII Typed Search Operator Catalog)
        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(
            withTitle: "Search Operators & Commands Reference",
            action: #selector(handleOpenHelpReference(_:)),
            keyEquivalent: "?"
        )
        helpMenu.addItem(.separator())

        let insertSubmenuItem = NSMenuItem(title: "Insert Typed Search Operator", action: nil, keyEquivalent: "")
        let insertSubmenu = NSMenu(title: "Insert Typed Search Operator")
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

    @objc private func handleNewSlipCommand(_ sender: Any?) {
        flushCurrentSession(freezeFilename: true)
        startNewEmptySlipSession()
    }

    private func startNewEmptySlipSession() {
        conflictBannerLabel.isHidden = true
        currentSession = ActiveNoteSession(creationDate: Date())
        isProgrammaticBufferLoad = true
        editorTextView.string = ""
        editorTextView.applyTwoPrimitiveStyling()
        isProgrammaticBufferLoad = false
        notesTableView.deselectAll(nil)
        editorTextView.focusBodyCaretAtStart(in: mainWindow)
    }

    @objc private func handleFocusMasterSearch(_ sender: Any?) {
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

            folderController = VaultFolderController(rootFolderURL: pickedURL)
            mainWindow.title = "Tockslip — \(pickedURL.lastPathComponent)"
            refreshNotesList()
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
            _ = try? folderController.manualRenameSession(currentSession, newTitleText: input.stringValue)
            refreshNotesList()
            editorTextView.window?.makeFirstResponder(editorTextView)
        }
    }

    @objc private func handleMoveToTrashCommand(_ sender: Any?) {
        guard let url = currentSession.fileURL else {
            startNewEmptySlipSession()
            return
        }
        _ = try? folderController.moveNoteToSystemTrash(at: url)
        refreshNotesList()
        startNewEmptySlipSession()
    }

    @objc private func handleOpenHelpReference(_ sender: Any?) {
        if let existing = helpWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.center()
        win.title = "Tockslip — Search Operators & Commands Reference"

        let textView = InertPlainTextView()
        textView.isEditable = false
        textView.string = HelpCatalog.formattedReferenceText()
        textView.applyTwoPrimitiveStyling()

        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        win.contentView = scroll
        win.makeKeyAndOrderFront(nil)
        helpWindow = win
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

    // MARK: - NSTextViewDelegate & Debounced Persistence (Zero Focus Hijack)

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
        guard let outcome = try? folderController.saveSession(
            currentSession,
            allowAutoSlugRename: allowAutoSlug
        ) else { return }

        switch outcome {
        case .emptyDraftNotPersisted:
            break
        case .saved, .renamedAndSaved:
            conflictBannerLabel.isHidden = true
            refreshNotesListPreservingEditorCaret()
        case .conflictForked(let conflictURL):
            conflictBannerLabel.stringValue = "External sync update detected — your edits were safely preserved in \(conflictURL.lastPathComponent)"
            conflictBannerLabel.isHidden = false
            refreshNotesListPreservingEditorCaret()
        }
    }

    private func flushCurrentSession(freezeFilename: Bool) {
        saveDebounceWorkItem?.cancel()
        autoSlugWorkItem?.cancel()
        _ = try? folderController.saveSession(
            currentSession,
            allowAutoSlugRename: !currentSession.isFilenameFrozen
        )
        if freezeFilename {
            currentSession.freezeFilenameForFutureSessions()
        }
    }

    // MARK: - Master Search Box & Sidebar Table

    func controlTextDidChange(_ obj: Notification) {
        refreshNotesList()
    }

    private func refreshNotesList() {
        let q = masterSearchField?.stringValue ?? ""
        visibleNotes = folderController.listNotes(matchingQuery: q)
        notesTableView?.reloadData()
    }

    private func refreshNotesListPreservingEditorCaret() {
        let wasEditorFocused = (mainWindow.firstResponder === editorTextView)
        let savedSelection = editorTextView.selectedRange()
        refreshNotesList()
        if wasEditorFocused {
            mainWindow.makeFirstResponder(editorTextView)
            editorTextView.setSelectedRange(savedSelection)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        visibleNotes.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard visibleNotes.indices.contains(row) else { return nil }
        let entry = visibleNotes[row]
        let id = NSUserInterfaceItemIdentifier("SlipCell")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = id
            let tf = NSTextField(labelWithString: "")
            tf.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            tf.lineBreakMode = .byTruncatingTail
            tf.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(tf)
            cell.textField = tf
            NSLayoutConstraint.activate([
                tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        cell.textField?.stringValue = entry.relativePath
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = notesTableView.selectedRow
        guard visibleNotes.indices.contains(row) else { return }
        let selected = visibleNotes[row]
        if selected.url.standardizedFileURL == currentSession.fileURL?.standardizedFileURL {
            return
        }

        flushCurrentSession(freezeFilename: true)
        guard let content = try? folderController.readNoteCoordinated(at: selected.url) else { return }
        currentSession = ActiveNoteSession(existingURL: selected.url, content: content)
        conflictBannerLabel.isHidden = true

        isProgrammaticBufferLoad = true
        editorTextView.string = content
        editorTextView.applyTwoPrimitiveStyling()
        isProgrammaticBufferLoad = false
    }
}
