import AppKit
import CoreGraphics

/// macOS 27：可见的图标来自辅助功能，折叠的图标来自上一次看到它的扫描。
/// 分区以 MenuBarAgent 保存的位置为准，图标折叠后仍然有效。
public final class HostedMenuBarScanner {
    /// 菜单栏里的一个 BarTidy 间隔。
    public struct Gap: Sendable {
        public let gap: MenuBarGap
        public let agentKey: String
        public let frame: CGRect

        public init(gap: MenuBarGap, agentKey: String, frame: CGRect) {
            self.gap = gap
            self.agentKey = agentKey
            self.frame = frame
        }
    }

    /// 系统不允许 ⌘ 拖动的图标。
    private static let immovableIdentifiers: Set<String> = [
        "com.apple.menuextra.clock",
        "com.apple.menuextra.controlcenter"
    ]

    /// 图标上报的位置可能越过旁边间隔器的边缘这么多。
    private static let spacerEdgeTolerance: CGFloat = 3

    /// 见过的每个图标。折叠进 « 的图标不再上报，从这里补回。
    private var knownItems: [String: MenuBarItemSnapshot] = [:]
    private var agentKeyMatcher = AgentKeyMatcher()

    public init() {}

    /// 图标此刻的位置；没有显示在菜单栏里时为 nil，避免对着旧位置操作。
    @Sendable public static func liveFrame(of item: MenuBarItemSnapshot) -> CGRect? {
        let ownerKey = item.identity.ownerKey
        // 只问它所属的应用：询问全部应用可能要几秒。
        let pids = NSWorkspace.shared.runningApplications
            .filter { ($0.bundleIdentifier ?? $0.localizedName) == ownerKey || $0.processIdentifier == item.pid }
            .map(\.processIdentifier)
        let entries = AccessibilityItems.readVisible(of: Set(pids))
        let snapshots = MenuItemSnapshots.build(from: entries.map(rawItem(from:)), language: .system) { _ in .shown }
        return snapshots.first { $0.windowID == item.windowID }?.frame
    }

    /// - Parameters:
    ///   - entries: `HostedMenuBarReader.readVisibleEntries` 的结果。
    ///   - geometry: 没有保存位置的图标按它判断分区。
    ///   - anchors: 间隔器的键，即分区的边界。
    ///   - gaps: 和图标一起列出的间隔。
    /// - Returns: 从右到左排列的图标。
    public func scan(
        entries: [AccessibilityItems.Entry],
        geometry: SpacerGeometry,
        language: AppLanguage = .system,
        ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
        anchors: MenuBarAgentLayout.ZoneAnchors?,
        gaps: [Gap] = []
    ) -> [MenuBarItemSnapshot] {
        let positions = MenuBarAgentLayout.readPositions()
        let section: (CGRect, String?) -> MenuBarSection = { frame, key in
            if let anchors, let key, let position = positions[key],
               let section = MenuBarAgentLayout.section(ofPosition: position, positions: positions, anchors: anchors) {
                return section
            }
            return SectionClassifier.classifyHosted(itemFrame: frame, geometry: geometry)
        }
        let raw = assigningAgentKeys(to: entries.map(Self.rawItem(from:)), positions: positions, geometry: geometry, anchors: anchors)
        let visible = MenuItemSnapshots.build(from: raw, language: language) { section($0.frame, $0.agentKey) }
        let visibleKeys = Set(visible.map(\.id))
        let running = NSWorkspace.shared.runningApplications.map { (pid: $0.processIdentifier, bundleID: $0.bundleIdentifier) }
        let takenPIDs = Set((visible + knownItems.values).map(\.pid))
        // 显示区的图标只会折叠进 «；没有 « 却看不到，就是真的没了。
        let hasOverflow = HostedMenuBarReader.hasOverflow()

        var known: [String: MenuBarItemSnapshot] = [:]
        var folded: [MenuBarItemSnapshot] = []
        for (key, item) in knownItems where !visibleKeys.contains(key) {
            guard let pid = Self.currentPID(of: item, running: running, takenPIDs: takenPIDs) else {
                // 应用退出了。重开后图标一出现就被折叠，只能靠这份记录知道它。
                known[key] = item
                continue
            }
            let current = section(item.frame, item.menuBarAgentKey)
            if hasOverflow || current != .shown {
                let copy = Self.foldedCopy(of: item, pid: pid, section: current)
                known[key] = copy
                folded.append(copy)
            }
        }
        for item in visible {
            known[item.id] = item
        }
        knownItems = known

        let all = visible + folded + gaps.map { gap in
            Self.snapshot(of: gap, section: section(gap.frame, gap.agentKey), geometry: geometry, language: language, ownPID: ownPID)
        }
        if all.allSatisfy({ $0.menuBarAgentKey.flatMap { positions[$0] } != nil }) {
            // 同一应用的多个实例共用一个位置，它们之间按屏幕顺序排。
            return all.sorted { lhs, rhs in
                let left = positions[lhs.menuBarAgentKey!]!
                let right = positions[rhs.menuBarAgentKey!]!
                return left != right ? left < right : lhs.frame.maxX > rhs.frame.maxX
            }
        }
        return all.sorted { $0.frame.maxX > $1.frame.maxX }
    }

    /// 折叠的图标现在属于哪个进程。
    /// - Parameter takenPIDs: 已经有图标的进程，免得把应用的另一个实例当成重开的。
    /// - Returns: 原进程，或应用重开后的新进程；应用没在运行时为 nil。
    public static func currentPID(of item: MenuBarItemSnapshot, running: [(pid: pid_t, bundleID: String?)], takenPIDs: Set<pid_t>) -> pid_t? {
        if running.contains(where: { $0.pid == item.pid }) { return item.pid }
        guard let bundleID = item.bundleIdentifier else { return nil }
        return running.first { $0.bundleID == bundleID && !takenPIDs.contains($0.pid) }?.pid
    }

    private static func rawItem(from entry: AccessibilityItems.Entry) -> RawMenuItem {
        let isSystem = entry.bundleID == HostedMenuBarReader.menuBarAgentBundleID
        return RawMenuItem(
            windowID: nil,
            pid: entry.pid,
            bundleID: entry.bundleID,
            ownerName: entry.ownerName,
            title: entry.identifier,
            accessibilityDescription: entry.accessibilityDescription,
            frame: entry.frame,
            isOffscreen: false,
            isSystemImmovable: isSystem && immovableIdentifiers.contains(entry.identifier),
            isControlCenter: isSystem
        )
    }

    private static func snapshot(
        of item: Gap, section: MenuBarSection, geometry: SpacerGeometry, language: AppLanguage, ownPID: pid_t
    ) -> MenuBarItemSnapshot {
        let isFolded = (section == .hidden && !geometry.isHiddenExpanded) || (section == .alwaysHidden && !geometry.isAlwaysHiddenExpanded)
        return MenuBarItemSnapshot(
            windowID: MenuItemSnapshots.syntheticWindowID(pid: ownPID, persistenceKey: item.gap.persistenceKey),
            pid: ownPID,
            bundleIdentifier: nil,
            ownerName: "",
            windowTitle: "",
            identity: item.gap.identity,
            frame: item.frame,
            isOffscreen: isFolded,
            isSystemImmovable: false,
            currentSection: section,
            customDisplayName: L10n.text(.gapName, lang: language),
            menuBarAgentKey: item.agentKey
        )
    }

    private static func foldedCopy(of item: MenuBarItemSnapshot, pid: pid_t, section: MenuBarSection) -> MenuBarItemSnapshot {
        MenuBarItemSnapshot(
            windowID: pid == item.pid ? item.windowID : MenuItemSnapshots.syntheticWindowID(pid: pid, persistenceKey: item.identity.persistenceKey),
            pid: pid,
            bundleIdentifier: item.bundleIdentifier,
            ownerName: item.ownerName,
            windowTitle: item.windowTitle,
            identity: item.identity,
            frame: item.frame,
            isOffscreen: true,
            isSystemImmovable: item.isSystemImmovable,
            currentSection: section,
            customDisplayName: item.customDisplayName,
            fallbackSymbolName: item.fallbackSymbolName,
            menuBarAgentKey: item.menuBarAgentKey,
            alternateAgentKeys: item.alternateAgentKeys
        )
    }

    /// 给图标配上 MenuBarAgent 的键，配不上的保持为空。
    private func assigningAgentKeys(
        to items: [RawMenuItem], positions: [String: Int], geometry: SpacerGeometry, anchors: MenuBarAgentLayout.ZoneAnchors?
    ) -> [RawMenuItem] {
        var slots = items.enumerated().map { index, item in
            let isSystem = item.bundleID == HostedMenuBarReader.menuBarAgentBundleID
            return (edge: item.frame.maxX, item: Optional(index), icon: isSystem
                ? AgentKeyMatcher.Icon(bundleID: nil, moduleKey: MenuBarAgentLayout.moduleKey(forIdentifier: item.title))
                : AgentKeyMatcher.Icon(bundleID: item.bundleID))
        }
        // 收起的间隔器位置不准，但它左边什么都看不到。
        func addSpacer(_ key: String?, frame: CGRect?, isExpanded: Bool) {
            guard let key, let edge = isExpanded ? frame.map({ $0.maxX + Self.spacerEdgeTolerance }) : -.infinity else { return }
            slots.append((edge, nil, .init(bundleID: nil, moduleKey: key)))
        }
        addSpacer(anchors?.hiddenSpacerKey, frame: geometry.hiddenSpacerFrame, isExpanded: geometry.isHiddenExpanded)
        if geometry.isHiddenExpanded {
            addSpacer(anchors?.alwaysHiddenSpacerKey, frame: geometry.alwaysHiddenSpacerFrame, isExpanded: geometry.isAlwaysHiddenExpanded)
        }
        slots.sort { $0.edge > $1.edge }

        let matches = agentKeyMatcher.match(slots.map(\.icon), positions: positions, isOrderReliable: !Self.hasOverlap(items))
        var result = items
        for (slot, match) in zip(slots, matches) {
            guard let index = slot.item else { continue }
            result[index].agentKey = match.key
            result[index].alternateAgentKeys = match.alternates
        }
        return result
    }

    /// MenuBarAgent 重启后，有些应用仍报告旧位置，会和别的图标重叠，这时顺序不可信。
    private static func hasOverlap(_ items: [RawMenuItem]) -> Bool {
        // 保护指示器被系统隐藏时总是叠在别的图标上。
        let frames = items.filter { $0.bundleID != ProtectionIndicator.bundleID }.map(\.frame).sorted { $0.midX < $1.midX }
        return zip(frames, frames.dropFirst()).contains { $0.maxX > $1.midX }
    }
}
