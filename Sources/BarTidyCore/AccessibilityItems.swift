import AppKit
import ApplicationServices

/// 通过辅助功能读取各应用自己上报的菜单栏图标。两种菜单栏都用它，改动后三个系统都要测。
public enum AccessibilityItems {
    /// 应用上报的一个可见图标。
    public struct Entry: Sendable {
        public let pid: pid_t
        public let bundleID: String?
        public let ownerName: String
        /// 固定的 `AXIdentifier`，如 `com.apple.menuextra.wifi`；多数第三方图标为空。
        public let identifier: String
        /// 本地化的 `AXDescription`，只用于显示。
        public let accessibilityDescription: String
        /// 全局坐标，原点在主屏左上角。
        public let frame: CGRect
    }

    static let extrasMenuBarAttribute = "AXExtrasMenuBar"
    static let liveActivitySubrole = "AXLiveActivity"
    /// « 按钮；展开后标识多一个 `-expanded` 后缀。
    static let overflowIndicatorIdentifier = "menu-bar-overflow-indicator"

    /// 图标的纵坐标离 0 不会超过这个距离；被折叠的图标会报告在很靠下的位置。
    private static let barTolerance: CGFloat = 12
    /// 点击 ••• 时要等这个结果，所以比一般的等待短。
    private static let appMenusTimeout: Float = 0.1
    /// 图标中心与窗口中心允许的偏差。
    private static let pressTolerance: CGFloat = 4

    /// 读取除 `ownPID` 外所有应用的图标。要逐个询问应用，可能超过 0.4 秒。
    public static func readVisible(excluding ownPID: pid_t) -> [Entry] {
        NSWorkspace.shared.runningApplications
            .filter { $0.processIdentifier > 0 && $0.processIdentifier != ownPID }
            .flatMap(readVisible(of:))
    }

    public static func readVisible(of pids: Set<pid_t>) -> [Entry] {
        NSWorkspace.shared.runningApplications
            .filter { pids.contains($0.processIdentifier) }
            .flatMap(readVisible(of:))
    }

    /// 找出某个状态窗口画的是哪个图标：图标中心要在窗口内，有多个时取最近的。
    public static func indexOfItem(drawnBy windowFrame: CGRect, in itemFrames: [CGRect]) -> Int? {
        let candidates = itemFrames.indices.filter { index in
            let frame = itemFrames[index]
            return windowFrame.minX <= frame.midX && frame.midX <= windowFrame.maxX
                && abs(frame.midY - windowFrame.midY) <= barTolerance
        }
        return candidates.min { abs(itemFrames[$0].midX - windowFrame.midX) < abs(itemFrames[$1].midX - windowFrame.midX) }
    }

    /// 当前应用的菜单在哪里结束。没有权限，或菜单栏属于 BarTidy 自己时为 nil。
    public static func appMenusTrailingEdge() -> CGFloat? {
        guard let app = NSWorkspace.shared.menuBarOwningApplication, app.processIdentifier != getpid() else {
            return nil
        }
        return AXUIElement.application(app.processIdentifier, timeout: appMenusTimeout)
            .element(kAXMenuBarAttribute)?.children.last?.frame?.maxX
    }

    /// 通过辅助功能按下图标，没有画出来的图标也能按到。
    /// - Returns: 那里没有图标时为 false。
    static func press(itemOf pid: pid_t, at itemFrame: CGRect) -> Bool {
        let app = AXUIElement.application(pid)
        guard let bar = app.element(extrasMenuBarAttribute),
              let item = items(in: bar).first(where: { $0.frame.map { abs($0.midX - itemFrame.midX) <= pressTolerance } ?? false }) else {
            return false
        }
        AXUIElementSetMessagingTimeout(item, AXUIElement.defaultTimeout)
        let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        // 弹出菜单的应用要等菜单关闭才回应，所以超时也算按到了。
        return result == .success || result == .cannotComplete
    }

    static func isInMenuBar(_ frame: CGRect) -> Bool {
        abs(frame.minY) <= barTolerance && frame.width > 1 && frame.height > 1
    }

    private static func readVisible(of app: NSRunningApplication) -> [Entry] {
        guard let bar = AXUIElement.application(app.processIdentifier).element(extrasMenuBarAttribute) else { return [] }
        let ownerName = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        return items(in: bar).compactMap { item in
            guard let frame = item.frame, isInMenuBar(frame) else { return nil }
            return Entry(
                pid: app.processIdentifier,
                bundleID: app.bundleIdentifier,
                ownerName: ownerName,
                identifier: item.string(kAXIdentifierAttribute) ?? "",
                accessibilityDescription: item.string(kAXDescriptionAttribute) ?? "",
                frame: frame
            )
        }
    }

    /// 系统图标可能多包一层 `AXGroup`，这里展开；« 按钮和实时活动不算图标。
    private static func items(in bar: AXUIElement) -> [AXUIElement] {
        bar.children.flatMap { child in
            child.string(kAXRoleAttribute) == kAXGroupRole
                ? child.children.filter { $0.string(kAXRoleAttribute) == kAXMenuBarItemRole }
                : [child]
        }.filter { item in
            item.string(kAXSubroleAttribute) != liveActivitySubrole
                && !(item.string(kAXIdentifierAttribute) ?? "").hasPrefix(overflowIndicatorIdentifier)
        }
    }
}
