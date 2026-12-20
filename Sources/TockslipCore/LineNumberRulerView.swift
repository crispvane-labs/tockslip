// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation

/// Pure logical line-number helper for programmer-style editor gutters (1-based).
public enum LineNumberCalculator {

    /// Returns the total logical line count for `text` (an empty note has 1 line; a trailing
    /// newline adds a new empty line at the end, matching programmer editors).
    public static func lineCount(for text: String) -> Int {
        lineStartOffsets(for: text).count
    }

    /// Returns the UTF-16 start offset of every 1-based logical line in `text`.
    public static func lineStartOffsets(for text: String) -> [Int] {
        let nsText = text as NSString
        let length = nsText.length
        if length == 0 {
            return [0]
        }
        var starts: [Int] = []
        var index = 0
        while index < length {
            starts.append(index)
            let range = nsText.lineRange(for: NSRange(location: index, length: 0))
            let nextIndex = NSMaxRange(range)
            if nextIndex <= index {
                break
            }
            index = nextIndex
        }
        let lastUnit = nsText.character(at: length - 1)
        if lastUnit == 0x0A || lastUnit == 0x0D {
            starts.append(length)
        }
        return starts
    }
}

/// Persists whether the programmer-style Line Number gutter is visible in `UserDefaults`
/// so the user's Settings preference survives app quits, macOS restarts, and shutdowns.
public final class LineNumberPreferenceStore {
    public static let showLineNumbersKey = "TockslipShowLineNumbersV1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isLineNumbersVisible: Bool {
        get {
            if let stored = defaults.object(forKey: Self.showLineNumbersKey) as? Bool {
                return stored
            }
            return true
        }
        set {
            defaults.set(newValue, forKey: Self.showLineNumbersKey)
            _ = defaults.synchronize()
        }
    }
}

/// Programmer-style vertical line-number gutter (`NSRulerView`) aligned to logical lines
/// in `InertPlainTextView`, with pure high-contrast monochrome styling for Light & Dark modes.
@MainActor
public final class LineNumberRulerView: NSRulerView {
    private weak var targetTextView: InertPlainTextView?
    private var isDarkAppearance: Bool = false
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    public init(scrollView: NSScrollView, textView: InertPlainTextView) {
        self.targetTextView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 44
        configureNotifications(scrollView: scrollView, textView: textView)
    }

    @available(*, unavailable)
    public required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func configureNotifications(scrollView: NSScrollView, textView: InertPlainTextView) {
        scrollView.contentView.postsBoundsChangedNotifications = true
        textView.postsFrameChangedNotifications = true

        let nc = NotificationCenter.default
        let boundsToken = nc.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.needsDisplay = true
            }
        }
        let frameToken = nc.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: textView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshLineNumbers()
            }
        }
        observers.append(contentsOf: [boundsToken, frameToken])

        if let storage = textView.textStorage {
            let textToken = nc.addObserver(
                forName: NSTextStorage.didProcessEditingNotification,
                object: storage,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshLineNumbers()
                }
            }
            observers.append(textToken)
        }
    }

    public func applyMonochromeStyle(isDark: Bool) {
        isDarkAppearance = isDark
        needsDisplay = true
    }

    public func refreshLineNumbers() {
        updateRuleThicknessIfNeeded()
        needsDisplay = true
    }

    private func gutterFont() -> NSFont {
        let baseSize = targetTextView?.currentBodyFontSize ?? InertPlainTextView.defaultBodyFontSize
        let size = max(10.0, baseSize - 2.0)
        return NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
    }

    private func updateRuleThicknessIfNeeded() {
        guard let textView = targetTextView else { return }
        let totalLines = max(1, LineNumberCalculator.lineCount(for: textView.string))
        let digits = max(2, String(totalLines).count)
        let sample = String(repeating: "8", count: digits) as NSString
        let width = ceil(sample.size(withAttributes: [.font: gutterFont()]).width) + 20.0
        let desired = max(44.0, width)
        if abs(ruleThickness - desired) > 0.5 {
            ruleThickness = desired
        }
    }

    public override func drawHashMarksAndLabels(in rect: NSRect) {
        let bgColor: NSColor = isDarkAppearance ? .black : .white
        let fgColor: NSColor = isDarkAppearance ? .white : .black

        bgColor.setFill()
        bounds.fill()

        // 1pt monochrome right hairline separating the line-number column from the editor
        fgColor.setFill()
        NSRect(x: bounds.maxX - 1.0, y: rect.minY, width: 1.0, height: rect.height).fill()

        guard let textView = targetTextView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else {
            return
        }

        let font = gutterFont()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fgColor
        ]

        let visibleRect = textView.visibleRect
        let relativePoint = convert(NSPoint.zero, from: textView)
        let originY = relativePoint.y + textView.textContainerOrigin.y
        let nsText = textView.string as NSString
        let totalLength = nsText.length

        func drawNumber(_ number: Int, inLineRect lineRect: NSRect) {
            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attrs)
            let drawY = originY + lineRect.minY + max(0, (lineRect.height - size.height) / 2.0)
            let drawX = max(4.0, bounds.width - size.width - 10.0)
            if drawY + size.height >= rect.minY - 20 && drawY <= rect.maxY + 20 {
                label.draw(at: NSPoint(x: drawX, y: drawY), withAttributes: attrs)
            }
        }

        if totalLength == 0 {
            let extra = layoutManager.extraLineFragmentRect
            let fallbackHeight = max(font.pointSize * 1.4, extra.height)
            drawNumber(1, inLineRect: NSRect(x: 0, y: extra.minY, width: 0, height: fallbackHeight))
            return
        }

        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let firstVisibleChar = layoutManager.characterIndexForGlyph(at: visibleGlyphRange.location)
        let lastVisibleChar = NSMaxRange(layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil))

        var lineNumber = 1
        var index = 0
        while index < firstVisibleChar && index < totalLength {
            let range = nsText.lineRange(for: NSRange(location: index, length: 0))
            let nextIndex = NSMaxRange(range)
            if nextIndex <= index { break }
            index = nextIndex
            lineNumber += 1
        }

        while index < totalLength {
            let range = nsText.lineRange(for: NSRange(location: index, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: index)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil, withoutAdditionalLayout: false)
            drawNumber(lineNumber, inLineRect: lineRect)

            let nextIndex = NSMaxRange(range)
            if nextIndex <= index { break }
            index = nextIndex
            lineNumber += 1

            if index > lastVisibleChar {
                break
            }
        }

        if index == totalLength && layoutManager.extraLineFragmentRect.height > 0 {
            drawNumber(lineNumber, inLineRect: layoutManager.extraLineFragmentRect)
        }
    }
}
