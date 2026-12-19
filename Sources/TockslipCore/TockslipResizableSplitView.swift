// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation

/// Persists the macOS notes sidebar collapsed/open state in `UserDefaults` so it survives
/// app quits, macOS restarts, and system shutdowns.
public final class SidebarStateStore {
    public static let collapsedDefaultsKey = "TockslipSidebarCollapsedV1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isSidebarCollapsed: Bool {
        get {
            defaults.bool(forKey: Self.collapsedDefaultsKey)
        }
        set {
            defaults.set(newValue, forKey: Self.collapsedDefaultsKey)
            _ = defaults.synchronize()
        }
    }
}

/// Deterministic, human-resizable 2-pane horizontal split view (`Sidebar | Editor`)
/// engineered to prevent AppKit Auto Layout compression-resistance locks (`750 > 490`),
/// preserve a minimum editor reading canvas, and expose a generous `12 pt` drag handle.
@MainActor
public final class TockslipResizableSplitView: NSSplitView, NSSplitViewDelegate {
    public let minimumLeadingWidth: CGFloat
    public let minimumTrailingWidth: CGFloat
    public let maximumLeadingFraction: CGFloat
    public let defaultLeadingWidth: CGFloat
    public let interactiveGrabThickness: CGFloat

    public private(set) var lastExpandedLeadingWidth: CGFloat
    public private(set) var isLeadingCollapsed: Bool = false

    public init(
        frame frameRect: NSRect,
        minimumLeadingWidth: CGFloat = 220,
        minimumTrailingWidth: CGFloat = 340,
        maximumLeadingFraction: CGFloat = 0.62,
        defaultLeadingWidth: CGFloat = 300,
        interactiveGrabThickness: CGFloat = 12
    ) {
        self.minimumLeadingWidth = minimumLeadingWidth
        self.minimumTrailingWidth = minimumTrailingWidth
        self.maximumLeadingFraction = maximumLeadingFraction
        self.defaultLeadingWidth = defaultLeadingWidth
        self.interactiveGrabThickness = interactiveGrabThickness
        self.lastExpandedLeadingWidth = defaultLeadingWidth
        super.init(frame: frameRect)
        self.isVertical = true
        self.dividerStyle = .thin
        self.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Attaches the leading sidebar and trailing editor panes using frame-managed outer split
    /// coordinates so inner Auto Layout constraints never lock the divider at priority `490`.
    public func configurePanes(
        leading: NSView,
        trailing: NSView,
        initialLeadingWidth: CGFloat? = nil,
        initialCollapsed: Bool = false
    ) {
        subviews.forEach { $0.removeFromSuperview() }

        leading.translatesAutoresizingMaskIntoConstraints = true
        trailing.translatesAutoresizingMaskIntoConstraints = true
        leading.autoresizingMask = [.width, .height]
        trailing.autoresizingMask = [.width, .height]

        let desired = initialLeadingWidth ?? defaultLeadingWidth
        lastExpandedLeadingWidth = desired
        isLeadingCollapsed = false
        leading.isHidden = false

        addSubview(leading)
        addSubview(trailing)
        setHoldingPriority(NSLayoutConstraint.Priority(260), forSubviewAt: 0)
        setHoldingPriority(NSLayoutConstraint.Priority(240), forSubviewAt: 1)

        if initialCollapsed {
            setLeadingCollapsed(true)
        } else {
            setSidebarWidth(desired)
        }
    }

    public func clampedLeadingWidth(for proposed: CGFloat, totalWidth: CGFloat) -> CGFloat {
        let available = max(0, totalWidth - dividerThickness)
        if available <= minimumLeadingWidth {
            return max(0, available)
        }
        let upperByTrailing = max(minimumLeadingWidth, available - minimumTrailingWidth)
        let upperByFraction = max(minimumLeadingWidth, floor(totalWidth * maximumLeadingFraction))
        let maxAllowed = min(upperByTrailing, upperByFraction)
        return min(max(proposed, minimumLeadingWidth), maxAllowed)
    }

    public func setSidebarWidth(_ width: CGFloat) {
        guard subviews.count == 2 else { return }
        if isLeadingCollapsed {
            isLeadingCollapsed = false
            subviews[0].isHidden = false
        }
        let totalW = bounds.width > 0
            ? bounds.width
            : (minimumLeadingWidth + minimumTrailingWidth + dividerThickness)
        let clamped = clampedLeadingWidth(for: width, totalWidth: totalW)
        lastExpandedLeadingWidth = clamped
        applyLayoutForCurrentBounds(preferredLeadingWidth: clamped)
        setPosition(clamped, ofDividerAt: 0)
        layoutSubtreeIfNeeded()
    }

    public func resetSidebarWidth() {
        setSidebarWidth(defaultLeadingWidth)
    }

    public override var dividerThickness: CGFloat {
        isLeadingCollapsed ? 0 : super.dividerThickness
    }

    public override func drawDivider(in rect: NSRect) {
        guard !isLeadingCollapsed else { return }
        super.drawDivider(in: rect)
    }

    public func setLeadingCollapsed(_ collapsed: Bool) {
        guard subviews.count == 2 else { return }
        isLeadingCollapsed = collapsed
        subviews[0].isHidden = isLeadingCollapsed
        applyLayoutForCurrentBounds(preferredLeadingWidth: lastExpandedLeadingWidth)
        if !isLeadingCollapsed {
            setPosition(lastExpandedLeadingWidth, ofDividerAt: 0)
        }
        layoutSubtreeIfNeeded()
        needsDisplay = true
    }

    public func toggleLeadingSidebar() {
        setLeadingCollapsed(!isLeadingCollapsed)
    }

    private func applyLayoutForCurrentBounds(preferredLeadingWidth: CGFloat) {
        guard subviews.count == 2 else { return }
        let leading = subviews[0]
        let trailing = subviews[1]
        let totalW = bounds.width
        let totalH = bounds.height
        guard totalW > 0, totalH > 0 else { return }

        if isLeadingCollapsed || leading.isHidden {
            let preservedW = max(minimumLeadingWidth, lastExpandedLeadingWidth)
            leading.frame = NSRect(x: -preservedW, y: 0, width: preservedW, height: totalH)
            trailing.frame = NSRect(x: 0, y: 0, width: totalW, height: totalH)
            return
        }

        let divW = dividerThickness
        let leadingW = clampedLeadingWidth(for: preferredLeadingWidth, totalWidth: totalW)
        lastExpandedLeadingWidth = leadingW
        let trailingX = leadingW + divW
        let trailingW = max(0, totalW - trailingX)

        leading.frame = NSRect(x: 0, y: 0, width: leadingW, height: totalH)
        trailing.frame = NSRect(x: trailingX, y: 0, width: trailingW, height: totalH)
    }

    // MARK: - NSSplitViewDelegate

    public func splitView(
        _ splitView: NSSplitView,
        constrainMinCoordinate proposedMinimumPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        minimumLeadingWidth
    }

    public func splitView(
        _ splitView: NSSplitView,
        constrainMaxCoordinate proposedMaximumPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        clampedLeadingWidth(for: .greatestFiniteMagnitude, totalWidth: splitView.bounds.width)
    }

    public func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        false
    }

    public override var dividerColor: NSColor {
        TockslipMonochromePalette.outline
    }

    public func splitView(_ splitView: NSSplitView, shouldHideDividerAt dividerIndex: Int) -> Bool {
        isLeadingCollapsed
    }

    public func splitView(
        _ splitView: NSSplitView,
        effectiveRect proposedEffectiveRect: NSRect,
        forDrawnRect drawnRect: NSRect,
        ofDividerAt dividerIndex: Int
    ) -> NSRect {
        guard !isLeadingCollapsed else { return .zero }
        let halfPad = max(0, (interactiveGrabThickness - drawnRect.width) / 2.0)
        return drawnRect.insetBy(dx: -halfPad, dy: 0)
    }

    public func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize oldSize: NSSize) {
        guard subviews.count == 2 else {
            adjustSubviews()
            return
        }
        let currentLeading = subviews[0].frame.width
        let preferred = (currentLeading >= minimumLeadingWidth) ? currentLeading : lastExpandedLeadingWidth
        applyLayoutForCurrentBounds(preferredLeadingWidth: preferred)
    }

    public func splitViewDidResizeSubviews(_ notification: Notification) {
        guard subviews.count == 2, !isLeadingCollapsed, !subviews[0].isHidden else { return }
        let w = subviews[0].frame.width
        if w >= minimumLeadingWidth {
            lastExpandedLeadingWidth = w
        }
    }
}
