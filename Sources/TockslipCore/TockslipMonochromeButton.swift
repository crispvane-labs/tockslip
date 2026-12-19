// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation

/// High-contrast monochrome rounded button for Tockslip macOS:
/// - Four rounded corners (`cornerRadius = 8`)
/// - Light Mode: pure black (`#000000`) background, pure white (`#FFFFFF`) text
/// - Dark Mode: pure white (`#FFFFFF`) background, pure black (`#000000`) text
/// - Dynamically prepends `"✓ "` immediately before the button title when clicked or active/selected
///   without ever duplicating the tick symbol.
@MainActor
public final class TockslipMonochromeButton: NSButton {
    public let baseTitle: String
    public private(set) var isTickActive: Bool = false
    private var lastIsDark: Bool = false
    private var flashResetWorkItem: DispatchWorkItem?

    public init(title: String, target: AnyObject?, action: Selector?) {
        self.baseTitle = title
        super.init(frame: .zero)
        self.target = target
        self.action = action
        self.isBordered = false
        self.focusRingType = .none
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        self.layer?.masksToBounds = true
        self.setButtonType(.momentaryChange)
        self.setAccessibilityLabel(title)
        applyMonochromeStyle(isDark: effectiveIsDark())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public var displayedTitle: String {
        Self.formattedTitle(baseTitle: baseTitle, isActive: isTickActive)
    }

    public static func formattedTitle(baseTitle: String, isActive: Bool) -> String {
        guard isActive else { return baseTitle }
        if baseTitle.hasPrefix("✓ ") || baseTitle.hasPrefix("✓") {
            return baseTitle
        }
        return "✓ \(baseTitle)"
    }

    public func setTickActive(_ active: Bool) {
        flashResetWorkItem?.cancel()
        flashResetWorkItem = nil
        isTickActive = active
        applyMonochromeStyle(isDark: lastIsDark)
    }

    /// Briefly displays the `✓ ` prefix on click for non-toggle action buttons.
    public func flashClickedTick(duration: TimeInterval = 0.6) {
        flashResetWorkItem?.cancel()
        isTickActive = true
        applyMonochromeStyle(isDark: lastIsDark)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.isTickActive = false
            self.applyMonochromeStyle(isDark: self.lastIsDark)
        }
        flashResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    public func applyMonochromeStyle(isDark: Bool) {
        lastIsDark = isDark
        let bgColor: NSColor = isDark ? .white : .black
        let fgColor: NSColor = isDark ? .black : .white

        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.backgroundColor = bgColor.cgColor

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: fgColor,
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .paragraphStyle: paragraph
        ]
        attributedTitle = NSAttributedString(string: displayedTitle, attributes: attrs)
        needsDisplay = true
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyMonochromeStyle(isDark: effectiveIsDark())
    }

    private func effectiveIsDark() -> Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}
