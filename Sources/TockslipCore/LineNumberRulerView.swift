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
        // `NSString.lineRange` ends a line at LF, CR, CRLF, NEL (U+0085), LINE SEPARATOR (U+2028)
        // and PARAGRAPH SEPARATOR (U+2029). A trailing terminator of any of these kinds opens a new
        // empty last line, so all of them must be recognised here or the count is one line short.
        if isLineTerminator(nsText.character(at: length - 1)) {
            starts.append(length)
        }
        return starts
    }

    static func isLineTerminator(_ unit: unichar) -> Bool {
        unit == 0x0A || unit == 0x0D || unit == 0x85 || unit == 0x2028 || unit == 0x2029
    }
}

/// Pure geometry for placing a gutter label beside a line of editor text.
public enum LineNumberGutterLayout {

    /// Returns the y-coordinate (flipped, top-left origin) at which to draw a line-number label so
    /// that its text baseline sits on the same baseline as the editor line it numbers.
    ///
    /// The editor uses `lineHeightMultiple = 1.6`, and TextKit puts the extra leading *above* the
    /// glyphs, so the text sits near the bottom of its line fragment. Centring the (smaller) label
    /// in the fragment therefore draws every number visibly higher than its line. Baseline
    /// alignment is what programmer editors do and stays correct for taller header lines and for
    /// any zoom level.
    ///
    /// - Parameters:
    ///   - fragmentMinY: top of the line fragment in the ruler's coordinate space.
    ///   - fragmentHeight: height of the line fragment.
    ///   - baselineOffsetInFragment: distance from the fragment top down to the text baseline, or
    ///     `nil` when unknown, in which case the label is centred vertically as a fallback.
    ///   - labelAscender: ascender of the gutter font.
    ///   - labelHeight: rendered height of the label.
    public static func labelOriginY(
        fragmentMinY: CGFloat,
        fragmentHeight: CGFloat,
        baselineOffsetInFragment: CGFloat?,
        labelAscender: CGFloat,
        labelHeight: CGFloat
    ) -> CGFloat {
        if let baseline = baselineOffsetInFragment, baseline > 0, baseline <= fragmentHeight + 0.5 {
            return fragmentMinY + baseline - labelAscender
        }
        return fragmentMinY + max(0, (fragmentHeight - labelHeight) / 2.0)
    }

    /// Baseline offset TextKit would use for an empty trailing line (the "extra line fragment"),
    /// which has no glyph to measure: the fragment bottom, minus paragraph spacing, minus descent.
    public static func estimatedBaselineOffset(
        fragmentHeight: CGFloat,
        bodyFontDescender: CGFloat,
        paragraphSpacing: CGFloat
    ) -> CGFloat? {
        let offset = fragmentHeight - max(0, paragraphSpacing) - abs(bodyFontDescender)
        return offset > 0 ? offset : nil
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

        let bodyFont = InertPlainTextView.bodyMonospaceFont(size: textView.currentBodyFontSize)
        let bodyParagraphSpacing = InertPlainTextView.defaultParagraphStyle(for: bodyFont).paragraphSpacing

        func drawNumber(_ number: Int, inLineRect lineRect: NSRect, baselineOffset: CGFloat?) {
            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attrs)
            let drawY = LineNumberGutterLayout.labelOriginY(
                fragmentMinY: originY + lineRect.minY,
                fragmentHeight: lineRect.height,
                baselineOffsetInFragment: baselineOffset,
                labelAscender: font.ascender,
                labelHeight: size.height
            )
            let drawX = max(4.0, bounds.width - size.width - 10.0)
            if drawY + size.height >= rect.minY - 20 && drawY <= rect.maxY + 20 {
                label.draw(at: NSPoint(x: drawX, y: drawY), withAttributes: attrs)
            }
        }

        if totalLength == 0 {
            let extra = layoutManager.extraLineFragmentRect
            let fallbackHeight = max(font.pointSize * 1.4, extra.height)
            drawNumber(
                1,
                inLineRect: NSRect(x: 0, y: extra.minY, width: 0, height: fallbackHeight),
                baselineOffset: extra.height > 0
                    ? LineNumberGutterLayout.estimatedBaselineOffset(
                        fragmentHeight: extra.height,
                        bodyFontDescender: bodyFont.descender,
                        paragraphSpacing: bodyParagraphSpacing
                    )
                    : nil
            )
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
            let baselineOffset = layoutManager.location(forGlyphAt: glyphIndex).y
            drawNumber(lineNumber, inLineRect: lineRect, baselineOffset: baselineOffset)

            let nextIndex = NSMaxRange(range)
            if nextIndex <= index { break }
            index = nextIndex
            lineNumber += 1

            if index > lastVisibleChar {
                break
            }
        }

        if index == totalLength && layoutManager.extraLineFragmentRect.height > 0 {
            let extra = layoutManager.extraLineFragmentRect
            drawNumber(
                lineNumber,
                inLineRect: extra,
                baselineOffset: LineNumberGutterLayout.estimatedBaselineOffset(
                    fragmentHeight: extra.height,
                    bodyFontDescender: bodyFont.descender,
                    paragraphSpacing: bodyParagraphSpacing
                )
            )
        }
    }
}
