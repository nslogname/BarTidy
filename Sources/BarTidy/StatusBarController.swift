import AppKit
import BarTidyCore

/// 菜单栏上的 •••：点击、右键、悬停和图标样式，以及分区的展开与收起。
///
/// 间隔器怎样藏住图标由 `SpacerLayout` 决定，这里不区分系统版本。
@MainActor
final class StatusBarController: NSObject {
    private static let hoverPollInterval: TimeInterval = 0.18
    private static let hoverMargin: CGFloat = 4

    private let items: ZoneItems
    private let layout: any SpacerLayout
    private var hoverTimer: Timer?
    /// Popup Bar 打开时 ••• 也显示为展开，间隔器则保持收起。
    private var isPopupBarShown = false
    private var showsUpdateBadge = false

    var onToggleClick: ((_ includeAlwaysHidden: Bool) -> Void)?
    var onRightClickMenu: ((_ sender: NSStatusBarButton) -> Void)?
    var onHoverEnter: (() -> Void)?

    init(items: ZoneItems, layout: any SpacerLayout) {
        self.items = items
        self.layout = layout
        super.init()
    }

    func setup(alwaysHiddenEnabled: Bool, hoverEnabled: Bool, showsZoneDividers: Bool, language: AppLanguage) {
        layout.prepare()
        items.showsZoneDividers = showsZoneDividers
        items.create(hasAlwaysHiddenZone: alwaysHiddenEnabled)
        if let button = items.toggle?.button {
            button.target = self
            button.action = #selector(handleToggleClicked(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
        }
        updateTooltip(language: language)
        updateHoverTracking(enabled: hoverEnabled)
        applyExpansion()
    }

    func updateTooltip(language: AppLanguage) {
        items.toggle?.button?.toolTip = L10n.text(.statusTooltip, lang: language)
    }

    // MARK: - 分区

    var isHiddenExpanded: Bool { items.isHiddenExpanded }
    var isAlwaysHiddenExpanded: Bool { items.isAlwaysHiddenExpanded }

    func configureAlwaysHiddenSpacer(enabled: Bool) {
        items.setAlwaysHiddenZone(enabled: enabled)
        applyExpansion()
    }

    func setZoneDividers(shown: Bool) {
        guard shown != items.showsZoneDividers else { return }
        items.showsZoneDividers = shown
        applyExpansion()
    }

    /// - Parameter forMovingAnchor: 只在移动图标时为 true，这时间隔器要作为落点的参照。
    func setExpanded(hidden: Bool, alwaysHidden: Bool, forMovingAnchor: Bool = false) {
        items.setExpanded(hidden: hidden, alwaysHidden: alwaysHidden, forMovingAnchor: forMovingAnchor)
        applyExpansion()
    }

    func setPopupBarShown(_ shown: Bool) {
        isPopupBarShown = shown
        updateToggleIcon()
    }

    func setUpdateBadge(shown: Bool) {
        guard shown != showsUpdateBadge else { return }
        showsUpdateBadge = shown
        updateToggleIcon()
    }

    /// 退出前放出所有图标，免得它们留在屏幕外。
    func resetAllSpacersForTermination() {
        updateHoverTracking(enabled: false)
        layout.releaseAll()
    }

    private func applyExpansion() {
        updateToggleIcon()
        layout.apply()
    }

    // MARK: - 位置

    func currentGeometry() -> SpacerGeometry {
        items.geometry()
    }

    /// AppKit 坐标。
    func toggleScreenFrameAppKit() -> CGRect? {
        items.toggleWindowFrame
    }

    /// 用户能否看到 •••：没有被系统或其他菜单栏工具隐藏，在某个屏幕上，也没有被刘海挡住。
    func isToggleVisibleToUser() -> Bool {
        guard let window = items.toggle?.button?.window else { return false }
        // 菜单栏自动隐藏时，窗口也会报告为被遮挡。
        if NSMenu.menuBarVisible() && !window.occlusionState.contains(.visible) {
            return false
        }
        let frame = window.frame
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else {
            return false
        }
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
            return true
        }
        let notch = (screen.frame.minX + left.width)...(screen.frame.maxX - right.width)
        return !notch.contains(frame.minX) && !notch.contains(frame.maxX)
    }

    /// ••• 此刻确实看得见时的位置（AppKit 坐标）；全屏、锁屏或菜单栏自动隐藏时为 nil。
    var visibleToggleFrame: CGRect? {
        guard let window = items.toggle?.button?.window, window.occlusionState.contains(.visible), isToggleVisibleToUser() else { return nil }
        return window.frame
    }

    /// 主屏上留给图标的空间从哪里开始：刘海右边，没有刘海时取屏幕中间，因为每个应用的菜单宽度不同。
    func statusItemLeadingEdge() -> CGFloat? {
        guard let screen = NSScreen.screens.first else { return nil }
        return screen.auxiliaryTopRightArea.map { screen.frame.maxX - $0.width } ?? screen.frame.midX
    }

    // MARK: - 鼠标

    func updateHoverTracking(enabled: Bool) {
        hoverTimer?.invalidate()
        hoverTimer = nil
        guard enabled else { return }
        var wasInside = false
        hoverTimer = Timer.scheduledTimer(withTimeInterval: Self.hoverPollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let frame = self.items.toggleFrame, let cursor = CursorGuard.currentCursorLocation() else { return }
                let isInside = frame.insetBy(dx: -Self.hoverMargin, dy: -Self.hoverMargin).contains(cursor)
                if isInside && !wasInside {
                    self.onHoverEnter?()
                }
                wasInside = isInside
            }
        }
    }

    @objc private func handleToggleClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            onToggleClick?(false)
            return
        }
        // macOS 27 的点击事件不带修饰键，所以还要直接问键盘。
        let modifiers = event.modifierFlags.union(NSEvent.modifierFlags)
        if event.type == .rightMouseUp || modifiers.contains(.control) {
            onRightClickMenu?(sender)
            return
        }
        // ⌘ 拖动是系统自带的移动图标。
        if modifiers.contains(.command) {
            return
        }
        onToggleClick?(modifiers.contains(.option))
    }

    // MARK: - ••• 图标

    /// 收起时是实心圆点，展开时是空心圆圈；有新版本时右上角加一个红点。
    private func updateToggleIcon() {
        guard let button = items.toggle?.button else { return }
        button.image = Self.threeDots(hollow: isHiddenExpanded || isAlwaysHiddenExpanded || isPopupBarShown, hasBadge: showsUpdateBadge)
        button.title = ""
    }

    private static func threeDots(hollow: Bool, hasBadge: Bool) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let badgeDiameter: CGFloat = 5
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
            if hasBadge {
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: NSRect(x: size.width - badgeDiameter, y: size.height - badgeDiameter - 1, width: badgeDiameter, height: badgeDiameter)).fill()
            }
            return true
        }
        // 模板图只有一种颜色，画不出红点；这时靠 labelColor 跟随菜单栏的深浅。
        image.isTemplate = !hasBadge
        return image
    }
}
