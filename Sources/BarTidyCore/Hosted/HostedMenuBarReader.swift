import AppKit
import ApplicationServices

/// macOS 27：读取并操作 MenuBarAgent 的菜单栏。
///
/// 所有图标由它画在一个窗口里；被折叠进 « 的图标，连所属应用也不再上报。
public enum HostedMenuBarReader {
    /// 系统图标（Wi-Fi、控制中心、时钟、专注模式）也属于它。
    public static let menuBarAgentBundleID = "com.apple.MenuBarAgent"

    private static let expandedOverflowIndicatorIdentifier = AccessibilityItems.overflowIndicatorIdentifier + "-expanded"
    private static let slotWidthTolerance: CGFloat = 4

    private static let restartTimeout: TimeInterval = 10
    private static let restartPollInterval: UInt64 = 250_000_000
    /// 重启后各应用的图标需要时间重新接上。
    private static let restartSettleDelay: UInt64 = 3_000_000_000

    /// 菜单栏窗口的布局。
    public struct BarLayout: Sendable {
        /// 每个可见图标的格子。菜单栏很挤时，应用上报的位置会越界 1pt，格子之间则不会重叠。
        public let slots: [CGRect]
        /// 实时活动胶囊画出来的范围，会盖住旁边格子几个点。
        public let liveActivities: [CGRect]

        public init(slots: [CGRect], liveActivities: [CGRect]) {
            self.slots = slots
            self.liveActivities = liveActivities
        }
    }

    /// 叠在 « 按钮下面的图标，它们仍能感应到鼠标。
    public struct OverflowStack: Sendable {
        /// « 按钮和下面图标的范围，全局坐标。
        public let frame: CGRect
        /// 这些图标所属的应用。
        public let pids: Set<pid_t>

        public init(frame: CGRect, pids: Set<pid_t>) {
            self.frame = frame
            self.pids = pids
        }
    }

    /// 读取可见图标，位置以格子为准。要逐个询问应用，可能超过 0.4 秒。
    /// - Parameter ownPID: BarTidy 自己的进程，不列出它的间隔器。
    public static func readVisibleEntries(excluding ownPID: pid_t) -> [AccessibilityItems.Entry] {
        let entries = AccessibilityItems.readVisible(excluding: ownPID)
        let slots = readBarLayout().slots
        return entries.map { entry in
            guard entry.bundleID != menuBarAgentBundleID, let slot = slot(ofIconAt: entry.frame, in: slots) else {
                return entry
            }
            return AccessibilityItems.Entry(
                pid: entry.pid, bundleID: entry.bundleID, ownerName: entry.ownerName, identifier: entry.identifier,
                accessibilityDescription: entry.accessibilityDescription, frame: slot
            )
        }
    }

    /// 图标所在的格子。应用上报的宽度可能差 2pt，整个分区累加起来就不准了。
    /// - Returns: 宽度对不上时为 nil：分区收起时应用仍报告旧位置，那里已经是 BarTidy 的间隔器。
    public static func slot(ofIconAt frame: CGRect, in slots: [CGRect]) -> CGRect? {
        slots.first { $0.minX <= frame.midX && frame.midX < $0.maxX && abs($0.width - frame.width) <= slotWidthTolerance }
    }

    /// MenuBarAgent 没有响应时，两个列表都为空。
    public static func readBarLayout() -> BarLayout {
        var slots: [CGRect] = []
        var liveActivities: [CGRect] = []
        for element in barElements() {
            guard let frame = element.frame, AccessibilityItems.isInMenuBar(frame) else { continue }
            if element.string(kAXSubroleAttribute) == AccessibilityItems.liveActivitySubrole {
                // 胶囊展开后的图片比胶囊本身宽。
                liveActivities.append(element.children.compactMap(\.frame).reduce(frame) { $0.union($1) })
            } else if element.string(kAXRoleAttribute) == kAXGroupRole {
                slots.append(frame)
            }
        }
        return BarLayout(slots: slots, liveActivities: liveActivities)
    }

    /// MenuBarAgent 现在是否画着某个应用的图标。图标被移除后应用仍会上报，所以要看格子。
    public static func isIconDrawn(bundleID: String) -> Bool {
        guard let owner = runningApp(bundleID) else { return false }
        return barElements().flatMap(\.children).contains { $0.pid == owner.processIdentifier }
    }

    /// 展开或收起系统的 «。展开时折叠的图标都会排进菜单栏，也会像可见图标一样上报。
    /// - Returns: 状态是否改变；没有 « 或已经是目标状态时为 false。
    @discardableResult
    public static func setOverflowExpanded(_ expanded: Bool) -> Bool {
        guard let indicator = overflowIndicator() else { return false }
        let isExpanded = indicator.string(kAXIdentifierAttribute) == expandedOverflowIndicatorIdentifier
        guard isExpanded != expanded else { return false }
        return AXUIElementPerformAction(indicator, kAXPressAction as CFString) == .success
    }

    /// 是否有图标折叠在 « 里。
    public static func hasOverflow() -> Bool {
        overflowIndicator() != nil
    }

    /// - Returns: « 下面没有图标时为 nil。
    public static func readOverflowStack() -> OverflowStack? {
        guard let indicatorFrame = overflowIndicator()?.frame, let agent = agent() else { return nil }
        var area = indicatorFrame
        var pids: Set<pid_t> = []
        for slot in barElements() {
            guard let slotFrame = slot.frame, AccessibilityItems.isInMenuBar(slotFrame),
                  slotFrame.minX <= indicatorFrame.midX, indicatorFrame.midX <= slotFrame.maxX else {
                continue
            }
            let owners = slot.children.compactMap(\.pid).filter { $0 != agent.processIdentifier }
            guard !owners.isEmpty else { continue }
            pids.formUnion(owners)
            area = area.union(slotFrame)
        }
        return pids.isEmpty ? nil : OverflowStack(frame: area, pids: pids)
    }

    /// 重启 MenuBarAgent，让它重新读取保存的位置。launchd 会自动把它拉起来。
    /// - Returns: 新进程已经就绪时为 true。
    public static func restartMenuBarAgent() async -> Bool {
        guard let old = agent(), kill(old.processIdentifier, SIGTERM) == 0 else { return false }
        let deadline = Date().addingTimeInterval(restartTimeout)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: restartPollInterval)
            guard let current = agent(), current.processIdentifier != old.processIdentifier else { continue }
            if AXUIElement.application(current.processIdentifier).element(AccessibilityItems.extrasMenuBarAttribute) != nil {
                try? await Task.sleep(nanoseconds: restartSettleDelay)
                return true
            }
        }
        return false
    }

    private static func agent() -> NSRunningApplication? { runningApp(menuBarAgentBundleID) }

    /// 直接按标识查。遍历运行列表时每个应用都要跨进程查询，慢好几倍。
    private static func runningApp(_ bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }
    }

    /// 菜单栏窗口的直接子元素：图标的格子和实时活动。
    private static func barElements() -> [AXUIElement] {
        guard let agent = agent() else { return [] }
        return AXUIElement.application(agent.processIdentifier).elements(kAXWindowsAttribute).flatMap(\.children)
    }

    private static func overflowIndicator() -> AXUIElement? {
        guard let agent = agent(),
              let bar = AXUIElement.application(agent.processIdentifier).element(AccessibilityItems.extrasMenuBarAttribute) else {
            return nil
        }
        return bar.children
            .flatMap { $0.string(kAXRoleAttribute) == kAXGroupRole ? $0.children : [$0] }
            .first { ($0.string(kAXIdentifierAttribute) ?? "").hasPrefix(AccessibilityItems.overflowIndicatorIdentifier) }
    }
}
