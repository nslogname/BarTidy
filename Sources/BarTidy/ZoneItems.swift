import AppKit
import BarTidyCore

/// BarTidy 放在菜单栏里的状态项：•••、隐藏区和始终隐藏区的间隔器。
///
/// 只管创建和读取，间隔器多宽由 `SpacerLayout` 决定。
@MainActor
final class ZoneItems {
    static let toggleAutosaveName = "BarTidy.Toggle"
    static let hiddenSpacerAutosaveName = "BarTidy.HiddenSpacer"
    static let alwaysHiddenSpacerAutosaveName = "BarTidy.AlwaysHiddenSpacer"

    /// ••• 的内容宽度：圆点约 17pt，两侧各留 2.4pt，和 Wi-Fi 等系统图标一致。
    static let toggleLength: CGFloat = 22
    static let collapsedSpacerLength: CGFloat = 5_000
    static let expandedSpacerLength: CGFloat = 6
    /// 移动图标时间隔器宽一些，落点更好算。
    private static let movingAnchorSpacerLength: CGFloat = 12

    private let bar = NSStatusBar.system

    private(set) var toggle: NSStatusItem?
    private(set) var hiddenSpacer: NSStatusItem?
    private(set) var alwaysHiddenSpacer: NSStatusItem?

    private(set) var isHiddenExpanded = false
    private(set) var isAlwaysHiddenExpanded = false
    /// 正在移动图标，间隔器要当作落点的参照。
    private(set) var isMovingAnchorActive = false
    var showsZoneDividers = false

    // MARK: - 创建

    /// 三个状态项按从右到左的顺序创建。
    func create(hasAlwaysHiddenZone: Bool) {
        let toggle = bar.statusItem(withLength: Self.toggleLength)
        toggle.autosaveName = Self.toggleAutosaveName
        self.toggle = toggle
        putHiddenSpacer()
        setAlwaysHiddenZone(enabled: hasAlwaysHiddenZone)
    }

    func setAlwaysHiddenZone(enabled: Bool) {
        if enabled, alwaysHiddenSpacer == nil {
            alwaysHiddenSpacer = makeSpacer(named: Self.alwaysHiddenSpacerAutosaveName, length: Self.collapsedSpacerLength)
        } else if !enabled, let spacer = alwaysHiddenSpacer {
            remove(spacer)
            alwaysHiddenSpacer = nil
            isAlwaysHiddenExpanded = false
        }
    }

    func putHiddenSpacer() {
        hiddenSpacer = makeSpacer(named: Self.hiddenSpacerAutosaveName, length: Self.collapsedSpacerLength)
    }

    func removeHiddenSpacer() {
        hiddenSpacer.map(remove)
        hiddenSpacer = nil
    }

    func makeSpacer(named name: String, length: CGFloat) -> NSStatusItem {
        let spacer = bar.statusItem(withLength: length)
        spacer.autosaveName = name
        spacer.button?.appearsDisabled = true
        spacer.button?.title = ""
        return spacer
    }

    func remove(_ item: NSStatusItem) {
        bar.removeStatusItem(item)
    }

    // MARK: - 展开状态

    func setExpanded(hidden: Bool, alwaysHidden: Bool, forMovingAnchor: Bool) {
        isHiddenExpanded = hidden
        isAlwaysHiddenExpanded = alwaysHidden && alwaysHiddenSpacer != nil
        isMovingAnchorActive = forMovingAnchor
    }

    /// 设置间隔器的宽度，展开时可以画一条分隔线。
    /// - Parameter collapsedLength: 只在收起时计算；macOS 27 上要读一次菜单栏，比较慢。
    func apply(to spacer: NSStatusItem?, isExpanded: Bool, collapsedLength: @autoclosure () -> CGFloat, showsDivider: Bool) {
        guard let spacer, let button = spacer.button else { return }
        let openLength = isMovingAnchorActive ? Self.movingAnchorSpacerLength : Self.expandedSpacerLength
        spacer.length = isExpanded ? openLength : collapsedLength()
        button.title = ""
        button.image = isExpanded && showsDivider ? GapImage.divider(width: openLength) : nil
        button.appearsDisabled = button.image == nil
    }

    // MARK: - 位置

    /// ••• 的位置，全局坐标。macOS 27 上窗口的位置可能是旧的，优先用按钮的辅助功能位置。
    var toggleFrame: CGRect? {
        if let frame = toggle?.button?.accessibilityFrame(), frame.width > 0, frame.height > 0 {
            return Self.cgRect(fromAppKit: frame)
        }
        return toggleWindowFrame.map(Self.cgRect(fromAppKit:))
    }

    /// AppKit 坐标。
    var toggleWindowFrame: CGRect? {
        toggle?.button?.window?.frame
    }

    /// ••• 所在的屏幕上，图标最左能排到哪里：刘海右边或当前应用菜单的右边，取更靠右的。
    var leadingEdge: CGFloat? {
        let toggle = toggleWindowFrame ?? .zero
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: toggle.midX, y: toggle.midY)) })
            ?? NSScreen.screens.first else {
            return nil
        }
        let notch = screen.auxiliaryTopRightArea.map { screen.frame.maxX - $0.width }
        let menus = AccessibilityItems.appMenusTrailingEdge().flatMap { (screen.frame.minX...screen.frame.maxX).contains($0) ? $0 : nil }
        return [notch, menus].compactMap { $0 }.max() ?? screen.frame.midX
    }

    /// 三个状态项的窗口，扫描时要排除。
    var windowIDs: Set<CGWindowID> {
        Set([toggle, hiddenSpacer, alwaysHiddenSpacer].compactMap { item in
            item?.button?.window.flatMap { $0.windowNumber > 0 ? CGWindowID(exactly: $0.windowNumber) : nil }
        })
    }

    func geometry() -> SpacerGeometry {
        let screen = NSScreen.screens.first?.frame.size ?? CGSize(width: 1440, height: 900)
        return SpacerGeometry(
            screenBounds: CGRect(origin: .zero, size: screen),
            toggleFrame: windowFrame(of: toggle),
            hiddenSpacerFrame: windowFrame(of: hiddenSpacer),
            alwaysHiddenSpacerFrame: windowFrame(of: alwaysHiddenSpacer),
            isHiddenExpanded: isHiddenExpanded,
            isAlwaysHiddenExpanded: isAlwaysHiddenExpanded
        )
    }

    static func cgRect(fromAppKit rect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        return CGRect(x: rect.minX, y: primaryHeight - rect.minY - rect.height, width: rect.width, height: rect.height)
    }

    private func windowFrame(of item: NSStatusItem?) -> CGRect? {
        guard let window = item?.button?.window else { return nil }
        if window.windowNumber > 0, let id = CGWindowID(exactly: window.windowNumber),
           let frame = CGSBridge.shared.screenRect(for: id) {
            return frame
        }
        return Self.cgRect(fromAppKit: window.frame)
    }
}
