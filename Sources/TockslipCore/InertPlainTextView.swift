// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation

/// High-contrast pure black/white monochrome palette for macOS Light Aqua and Dark Aqua.
public enum TockslipMonochromePalette {
    public static let background = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .black : .white
    }

    public static let foreground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black
    }

    public static let outline = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black
    }
}

/// Hardened 2-Primitive AppKit `NSTextView` (Gates 4, 5, 13, 15, 16, 18, 19, 21):
/// - `SF Mono` 1.6x line height (anti-homograph clarity, `PingFang` CJK cascade)
/// - Strictly 2 visual styles: Plain UTF-8 Text + ATX Headers (`H1`–`H6`)
/// - Zero clickable links (`isAutomaticLinkDetectionEnabled = false`, `linkTextAttributes = [:]`)
/// - `Cmd + V` always pastes pure UTF-8 plain text (`pasteAsPlainText`)
/// - Context menu stripped of `"Open Link"` / `"Open URL"` dispatchers
/// - Zero inline autocomplete popups (`complete(_:)` disabled) & zero smart substitutions
@MainActor
public final class InertPlainTextView: NSTextView {
    public static let defaultBodyFontSize: CGFloat = 15.0
    public static let minBodyFontSize: CGFloat = 11.0
    public static let maxBodyFontSize: CGFloat = 32.0
    public static let zoomStepPoints: CGFloat = 1.5

    public private(set) var currentBodyFontSize: CGFloat = InertPlainTextView.defaultBodyFontSize
    public var hideMarkdownSyntax: Bool = false
    public var onEscapeFocusExit: (() -> Void)?

    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configureHardenedDefaults()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureHardenedDefaults()
    }

    public convenience init() {
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 680, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        self.init(frame: .zero, textContainer: container)
    }

    public func configureHardenedDefaults() {
        isRichText = false
        importsGraphics = false
        allowsImageEditing = false
        isEditable = true
        isSelectable = true
        allowsUndo = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainer?.widthTracksTextView = true

        // Gate 5 & 15: Disable all automatic link, data, quote, dash, emoticon/text replacement,
        // spellcheck, grammar, and smart-insert mutations so everything remains pure plain text.
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticTextCompletionEnabled = false
        smartInsertDeleteEnabled = false

        linkTextAttributes = [:]
        drawsBackground = true
        backgroundColor = TockslipMonochromePalette.background
        textColor = TockslipMonochromePalette.foreground
        insertionPointColor = TockslipMonochromePalette.foreground
        textContainerInset = NSSize(width: 32, height: 28)

        let bodyFont = Self.bodyMonospaceFont(size: currentBodyFontSize)
        let paragraph = Self.defaultParagraphStyle(for: bodyFont)
        font = bodyFont
        defaultParagraphStyle = paragraph
        typingAttributes = [
            .font: bodyFont,
            .foregroundColor: TockslipMonochromePalette.foreground,
            .paragraphStyle: paragraph
        ]

        // WCAG 2.2 AA Accessibility metadata
        setAccessibilityLabel("Note Body Editor")
        setAccessibilityRole(.textArea)
    }

    /// Attaches this text view cleanly to an `NSScrollView` with non-zero initial bounds
    /// and forced text layout so read-only reference/preview windows never render `0 x 0` blank.
    public func configureForScrollView(_ scrollView: NSScrollView) {
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = TockslipMonochromePalette.background

        let contentSize = scrollView.contentSize
        let width = max(contentSize.width, 320)
        let height = max(contentSize.height, 240)

        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        minSize = NSSize(width: 0, height: height)
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        frame = NSRect(origin: .zero, size: NSSize(width: width, height: height))

        if let container = textContainer {
            container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            container.widthTracksTextView = true
            layoutManager?.ensureLayout(for: container)
        }

        scrollView.documentView = self
        if let container = textContainer {
            layoutManager?.ensureLayout(for: container)
        }
    }

    public override func setFrameSize(_ newSize: NSSize) {
        var adjusted = newSize
        if let scrollHeight = enclosingScrollView?.contentSize.height, scrollHeight > 0, adjusted.height < scrollHeight {
            adjusted.height = scrollHeight
        }
        super.setFrameSize(adjusted)
    }

    public override func mouseDown(with event: NSEvent) {
        if let container = textContainer {
            let targetWidth = max(bounds.width - textContainerInset.width * 2, 100)
            if container.widthTracksTextView && abs(container.containerSize.width - targetWidth) > 1.0 {
                container.containerSize = NSSize(width: targetWidth, height: CGFloat.greatestFiniteMagnitude)
            }
            layoutManager?.ensureLayout(for: container)
        }
        super.mouseDown(with: event)
    }

    public static func bodyMonospaceFont(size: CGFloat = 15) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    public static func headerMonospaceFont(level: Int, baseBodySize: CGFloat = defaultBodyFontSize) -> NSFont {
        let scale = baseBodySize / defaultBodyFontSize
        let rawSize: CGFloat
        switch level {
        case 1: rawSize = 23
        case 2: rawSize = 20
        case 3: rawSize = 18
        case 4: rawSize = 16.5
        case 5: rawSize = 15.5
        default: rawSize = 15
        }
        return NSFont.monospacedSystemFont(ofSize: rawSize * scale, weight: .bold)
    }

    public func zoomInFont() {
        currentBodyFontSize = min(Self.maxBodyFontSize, currentBodyFontSize + Self.zoomStepPoints)
        let savedRange = selectedRange()
        applyTwoPrimitiveStyling()
        setSelectedRange(savedRange)
    }

    public func zoomOutFont() {
        currentBodyFontSize = max(Self.minBodyFontSize, currentBodyFontSize - Self.zoomStepPoints)
        let savedRange = selectedRange()
        applyTwoPrimitiveStyling()
        setSelectedRange(savedRange)
    }

    public func resetFontZoom() {
        currentBodyFontSize = Self.defaultBodyFontSize
        let savedRange = selectedRange()
        applyTwoPrimitiveStyling()
        setSelectedRange(savedRange)
    }

    public static func defaultParagraphStyle(for font: NSFont) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.6
        style.paragraphSpacing = 4
        return style
    }

    /// Gate 13: Always paste pure UTF-8 plain text, stripping rich HTML/RTF `NSLinkAttributeName` spans.
    public override func paste(_ sender: Any?) {
        pastePlainUTF8FromPasteboard(NSPasteboard.general)
    }

    public override func pasteAsRichText(_ sender: Any?) {
        pastePlainUTF8FromPasteboard(NSPasteboard.general)
    }

    public func pastePlainUTF8FromPasteboard(_ pasteboard: NSPasteboard) {
        guard isEditable else { return }
        guard let raw = pasteboard.string(forType: .string) else { return }
        // Normalize CRLF -> LF literal plain text with zero link attributes and zero visual emoticons.
        let literal = TockslipCoreEngine.sanitizePlainTextNoVisualEmoticons(raw)
        let range = selectedRange()
        if shouldChangeText(in: range, replacementString: literal) {
            replaceCharacters(in: range, with: literal)
            didChangeText()
            applyTwoPrimitiveStyling()
        }
    }

    /// Blocks visual color-emoji / graphical emoticon insertion via keyboard, dictation,
    /// or external pickers while preserving literal ASCII emoticons (`:)`, `:-)`), CJK, and Markdown.
    public override func insertText(_ string: Any, replacementRange: NSRange) {
        let raw: String
        if let str = string as? String {
            raw = str
        } else if let attr = string as? NSAttributedString {
            raw = attr.string
        } else {
            return
        }
        let sanitized = TockslipCoreEngine.sanitizePlainTextNoVisualEmoticons(raw)
        guard !sanitized.isEmpty else { return }
        super.insertText(sanitized, replacementRange: replacementRange)
    }

    public override func toggleAutomaticTextReplacement(_ sender: Any?) {
        isAutomaticTextReplacementEnabled = false
    }

    public override func toggleAutomaticQuoteSubstitution(_ sender: Any?) {
        isAutomaticQuoteSubstitutionEnabled = false
    }

    public override func toggleAutomaticDashSubstitution(_ sender: Any?) {
        isAutomaticDashSubstitutionEnabled = false
    }

    public override func toggleAutomaticLinkDetection(_ sender: Any?) {
        isAutomaticLinkDetectionEnabled = false
    }

    public override func toggleAutomaticDataDetection(_ sender: Any?) {
        isAutomaticDataDetectionEnabled = false
    }

    @objc public func orderFrontCharacterPalette(_ sender: Any?) {
        // Intentionally inert: Tockslip never opens the visual Emoji & Symbols picker.
    }

    /// Gate 13: Block clicking any link even if an external accessibility tool queries `clicked(onLink:at:)`.
    public override func clicked(onLink link: Any, at charIndex: Int) {
        // Intentionally inert: Tockslip never dispatches URLs.
    }

    /// Gate 19: Suppress all inline autocomplete popups.
    public override func complete(_ sender: Any?) {
        // Intentionally inert: zero inline popups.
    }

    /// WCAG 2.1.2 No Keyboard Trap: `Esc` exits editor focus cleanly when no IME marked text is active.
    public override func cancelOperation(_ sender: Any?) {
        if !hasMarkedText() {
            onEscapeFocusExit?()
        }
    }

    /// Gate 13: Scrub right-click context menu so `"Open Link"` / `"Open URL"` never appears.
    public override func menu(for event: NSEvent) -> NSMenu? {
        guard let baseMenu = super.menu(for: event) else { return nil }
        return Self.scrubbedContextMenu(from: baseMenu)
    }

    public static func scrubbedContextMenu(from sourceMenu: NSMenu) -> NSMenu {
        let cleanMenu = NSMenu(title: sourceMenu.title)
        let forbiddenSelectors: Set<String> = [
            "openLink:",
            "openURL:",
            "_openURL:",
            "_openLink:",
            "searchWithGoogle:",
            "orderFrontCharacterPalette:",
            "toggleAutomaticTextReplacement:",
            "toggleAutomaticQuoteSubstitution:",
            "toggleAutomaticDashSubstitution:",
            "toggleAutomaticLinkDetection:",
            "toggleAutomaticDataDetection:"
        ]

        for item in sourceMenu.items {
            let titleLower = item.title.lowercased()
            let actionName = item.action.map { NSStringFromSelector($0) } ?? ""
            if forbiddenSelectors.contains(actionName)
                || titleLower.contains("open link")
                || titleLower.contains("open url")
                || titleLower.contains("add link")
                || titleLower.contains("make link")
                || titleLower.contains("substitutions")
                || titleLower.contains("emoji")
                || titleLower.contains("character palette")
                || titleLower.contains("writing tools") {
                continue
            }
            if let copy = item.copy() as? NSMenuItem {
                cleanMenu.addItem(copy)
            }
        }
        return cleanMenu
    }

    /// Gate 5: Applies strictly the 2 ratified visual primitives (SF Mono Plain Text + ATX Headers H1..H6)
    /// while proactively removing `.link`, `.underlineStyle`, and `.attachment` attributes.
    public func applyTwoPrimitiveStyling() {
        guard let storage = textStorage else { return }
        let fullText = string
        let fullRange = NSRange(location: 0, length: (fullText as NSString).length)
        let bodyFont = Self.bodyMonospaceFont(size: currentBodyFontSize)
        let paragraph = Self.defaultParagraphStyle(for: bodyFont)

        storage.beginEditing()
        storage.removeAttribute(.link, range: fullRange)
        storage.removeAttribute(.underlineStyle, range: fullRange)
        storage.removeAttribute(.strikethroughStyle, range: fullRange)
        storage.removeAttribute(.attachment, range: fullRange)
        storage.setAttributes(
            [
                .font: bodyFont,
                .foregroundColor: TockslipMonochromePalette.foreground,
                .paragraphStyle: paragraph
            ],
            range: fullRange
        )

        for header in TockslipCoreEngine.extractATXHeaders(fullText) {
            if NSMaxRange(header.nsRange) <= fullRange.length {
                storage.addAttributes(
                    [
                        .font: Self.headerMonospaceFont(level: header.level, baseBodySize: currentBodyFontSize),
                        .foregroundColor: TockslipMonochromePalette.foreground
                    ],
                    range: header.nsRange
                )
            }
        }
        if hideMarkdownSyntax {
            MarkdownSyntaxHider.applyHiddenSyntaxAttributes(
                to: storage,
                fullText: fullText,
                baseBodyFont: bodyFont
            )
        }
        storage.endEditing()

        typingAttributes = [
            .font: bodyFont,
            .foregroundColor: TockslipMonochromePalette.foreground,
            .paragraphStyle: paragraph
        ]
    }

    /// Gate 4 & 21: Focuses blinking caret at Line 1, Column 0 immediately.
    public func focusBodyCaretAtStart(in targetWindow: NSWindow?) {
        setSelectedRange(NSRange(location: 0, length: 0))
        targetWindow?.makeFirstResponder(self)
    }
}
