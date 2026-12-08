import Foundation
import AppKit
import BarTidyCore

/// Manages BarTidy's sentinel NSStatusItems with seamless Bartender-style visuals:
/// - `toggleItem`: solid three dots (•••) when collapsed, hollow three circles (○○○) when expanded;
///   can be freely Cmd+Dragged anywhere in the Shown section (e.g. next to Wi-Fi).
/// - `hiddenSpacerItem`: 5000pt when collapsed (pushes Hidden items offscreen), 0pt (invisible, zero gap)
///   when expanded so hidden items sit flush next to the leftmost Shown item.
/// - `alwaysHiddenSpacerItem`: optional 3rd-zone barrier.
@MainActor
public final class StatusBarController: NSObject {
    public static let collapsedSpacerLength: CGFloat = 5_000
    public static let expandedSpacerLength: CGFloat = 6
    public static let movingAnchorSpacerLength: CGFloat = 12
    /// Toggle content width: the ~17pt dot row keeps ~2.4pt per side, matching system items like Wi-Fi.
    /// macOS adds the system status item spacing on top of this, just as for every other item.
    public static let toggleLength: CGFloat = 22

    private let statusBar = NSStatusBar.system
    private var toggleItem: NSStatusItem!
    private var hiddenSpacerItem: NSStatusItem!
    private var alwaysHiddenSpacerItem: NSStatusItem?

    private var hoverMonitorTimer: Timer?
    private var isMovingAnchorActive: Bool = false

    public private(set) var isHiddenExpanded: Bool = false
    public private(set) var isAlwaysHiddenExpanded: Bool = false

    public var onToggleClick: ((_ includeAlwaysHidden: Bool) -> Void)?
    public var onRightClickMenu: ((_ sender: NSStatusBarButton) -> Void)?
    public var onHoverEnter: (() -> Void)?

    public override init() {
        super.init()
    }

    public func setup(alwaysHiddenEnabled: Bool, hoverEnabled: Bool, language: AppLanguage = .system) {
        let toggle = statusBar.statusItem(withLength: Self.toggleLength)
        toggle.autosaveName = "BarTidy.Toggle"
        if let button = toggle.button {
            button.target = self
            button.action = #selector(handleToggleClicked(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
            button.toolTip = L10n.text(.statusTooltip, lang: language)
        }
        self.toggleItem = toggle

        let hiddenSpacer = statusBar.statusItem(withLength: Self.collapsedSpacerLength)
        hiddenSpacer.autosaveName = "BarTidy.HiddenSpacer"
        if let btn = hiddenSpacer.button {
            btn.appearsDisabled = true
            btn.title = ""
        }
        self.hiddenSpacerItem = hiddenSpacer

        configureAlwaysHiddenSpacer(enabled: alwaysHiddenEnabled)
        updateHoverTracking(enabled: hoverEnabled)
        applyExpansionVisuals()
    }

    public func updateTooltip(language: AppLanguage) {
        toggleItem?.button?.toolTip = L10n.text(.statusTooltip, lang: language)
    }

    public func configureAlwaysHiddenSpacer(enabled: Bool) {
        if enabled {
            if alwaysHiddenSpacerItem == nil {
                let spacer = statusBar.statusItem(withLength: Self.collapsedSpacerLength)
                spacer.autosaveName = "BarTidy.AlwaysHiddenSpacer"
                if let btn = spacer.button {
                    btn.appearsDisabled = true
                    btn.title = ""
                }
                alwaysHiddenSpacerItem = spacer
            }
        } else if let existing = alwaysHiddenSpacerItem {
            statusBar.removeStatusItem(existing)
            alwaysHiddenSpacerItem = nil
            isAlwaysHiddenExpanded = false
        }
        applyExpansionVisuals()
    }

    public func updateHoverTracking(enabled: Bool) {
        hoverMonitorTimer?.invalidate()
        hoverMonitorTimer = nil

        guard enabled else { return }
        var wasInside = false
        hoverMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let rect = self.toggleScreenFrameCG() else { return }
                guard let cursor = CursorGuard.currentCursorLocation() else { return }
                let inside = rect.insetBy(dx: -4, dy: -4).contains(cursor)
                if inside && !wasInside {
                    self.onHoverEnter?()
                }
                wasInside = inside
            }
        }
    }

    /// Sets the logical expansion state of the two sentinel spacers.
    /// Pass `forMovingAnchor: true` only during background Cmd+Drag moves so spacers expose a 12pt geometric anchor.
    public func setExpanded(hidden: Bool, alwaysHidden: Bool, forMovingAnchor: Bool = false) {
        self.isHiddenExpanded = hidden
        self.isAlwaysHiddenExpanded = alwaysHidden && (alwaysHiddenSpacerItem != nil)
        self.isMovingAnchorActive = forMovingAnchor
        applyExpansionVisuals()
    }

    /// Resets all spacers to 0pt prior to app quit so macOS immediately reveals all items.
    public func resetAllSpacersForTermination() {
        hoverMonitorTimer?.invalidate()
        hoverMonitorTimer = nil
        hiddenSpacerItem?.length = 0
        alwaysHiddenSpacerItem?.length = 0
    }

    /// Returns window IDs owned by BarTidy's sentinel NSStatusItems so the scanner excludes them.
    public func ownWindowIDs() -> Set<CGWindowID> {
        var ids: Set<CGWindowID> = []
        for item in [toggleItem, hiddenSpacerItem, alwaysHiddenSpacerItem] {
            if let num = item?.button?.window?.windowNumber, num > 0 {
                ids.insert(CGWindowID(num))
            }
        }
        return ids
    }

    public func toggleScreenFrameCG() -> CGRect? {
        guard let window = toggleItem?.button?.window else { return nil }
        return appKitToCGRect(window.frame)
    }

    public func toggleScreenFrameAppKit() -> CGRect? {
        toggleItem?.button?.window?.frame
    }

    public func currentGeometry() -> SpacerGeometry {
        let primaryScreen = NSScreen.screens.first
        let primaryBounds = primaryScreen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let screenCG = CGRect(x: 0, y: 0, width: primaryBounds.width, height: primaryBounds.height)

        func liveCGRect(for item: NSStatusItem?) -> CGRect? {
            guard let window = item?.button?.window else { return nil }
            if window.windowNumber > 0,
               let wsRect = CGSBridge.shared.screenRect(for: CGWindowID(window.windowNumber)) {
                return wsRect
            }
            return appKitToCGRect(window.frame)
        }

        return SpacerGeometry(
            screenBounds: screenCG,
            toggleFrame: liveCGRect(for: toggleItem),
            hiddenSpacerFrame: liveCGRect(for: hiddenSpacerItem),
            alwaysHiddenSpacerFrame: liveCGRect(for: alwaysHiddenSpacerItem),
            isHiddenExpanded: isHiddenExpanded,
            isAlwaysHiddenExpanded: isAlwaysHiddenExpanded
        )
    }

    private func applyExpansionVisuals() {
        // Bartender-style solid three dots (•••) when collapsed, hollow three circles (○○○) when expanded.
        if let button = toggleItem?.button {
            let expanded = isHiddenExpanded || isAlwaysHiddenExpanded
            button.image = Self.makeThreeDotsIcon(hollow: expanded)
            button.title = ""
        }

        let openLen = isMovingAnchorActive ? Self.movingAnchorSpacerLength : Self.expandedSpacerLength

        // Hidden spacer: 0pt seamless invisible divider when expanded, 5000pt barrier when collapsed.
        if let hiddenBtn = hiddenSpacerItem?.button {
            hiddenSpacerItem.length = isHiddenExpanded ? openLen : Self.collapsedSpacerLength
            hiddenBtn.title = ""
        }

        // Always-hidden spacer
        if let alwaysSpacer = alwaysHiddenSpacerItem, let alwaysBtn = alwaysSpacer.button {
            alwaysSpacer.length = isAlwaysHiddenExpanded ? openLen : Self.collapsedSpacerLength
            alwaysBtn.title = ""
        }
    }

    /// Crisp vector template image: three horizontal dots (solid when collapsed, hollow rings when expanded).
    private static func makeThreeDotsIcon(hollow: Bool) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let diameter: CGFloat = hollow ? 4.2 : 4.0
            let spacing: CGFloat = 2.6
            let totalWidth = diameter * 3 + spacing * 2
            let startX = (size.width - totalWidth) / 2.0
            let y = (size.height - diameter) / 2.0

            NSColor.labelColor.set()
            for i in 0..<3 {
                let x = startX + CGFloat(i) * (diameter + spacing)
                let rect = NSRect(x: x, y: y, width: diameter, height: diameter)
                let path = NSBezierPath(ovalIn: rect)
                if hollow {
                    path.lineWidth = 1.15
                    path.stroke()
                } else {
                    path.fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func handleToggleClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            onToggleClick?(false)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            onRightClickMenu?(sender)
            return
        }
        // Allow native Cmd+Drag repositioning of BarTidy's ••• icon anywhere in the Shown section.
        if event.modifierFlags.contains(.command) {
            return
        }
        let optionHeld = event.modifierFlags.contains(.option)
        onToggleClick?(optionHeld)
    }

    private func appKitToCGRect(_ rect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        return CGRect(
            x: rect.origin.x,
            y: primaryHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }
}
