import AppKit
import BarTidyCore

/// macOS 27：把从未见过的应用图标放到布局管理里「新图标」标记的位置，每个图标只放一次。
@MainActor
final class NewItemPlacer {
    /// 应用启动后创建图标的时间。
    private static let creationDelay: TimeInterval = 3
    /// 隐藏区为登记新图标展开多久，以及收起后系统登记需要的时间。
    private static let revealDelay: UInt64 = 1_500_000_000
    private static let registrationDelay: UInt64 = 2_000_000_000
    /// 预留位置时等待正在进行的移动：最长等待和检查间隔。
    private static let reservationTimeout: TimeInterval = 10
    private static let reservationRetryDelay: UInt64 = 100_000_000
    /// 不重启 MenuBarAgent 时，图标移到新位置需要的时间。
    private static let liveMoveDelay: UInt64 = 1_200_000_000

    private unowned let context: any MenuBarContext
    private let spacers: HostedSpacerLayout
    private let itemList: HostedItemList
    private let positions: AgentPositions
    private let restarter: AgentRestarter

    /// 已经为运行中的应用存好位置、图标还没出现的键。
    private var reservedKeys: Set<String> = []

    init(
        context: any MenuBarContext, spacers: HostedSpacerLayout, itemList: HostedItemList,
        positions: AgentPositions, restarter: AgentRestarter
    ) {
        self.context = context
        self.spacers = spacers
        self.itemList = itemList
        self.positions = positions
        self.restarter = restarter
    }

    // MARK: - 放置已经出现的新图标

    /// 定时调用。只在菜单栏出现的应用启动时系统不发通知，所以每次都比较一遍。
    /// - Returns: 全部查过、没有要处理的，为 true；否则下次还要再查。
    func placeIfNeeded() async -> Bool {
        guard !context.isReconciling, itemList.hasSeenAll, context.permissions.accessibilityGranted,
              NSEvent.pressedMouseButtons == 0, let anchors = spacers.anchors else {
            return false
        }
        var saved = MenuBarAgentLayout.readPositions()
        guard !saved.isEmpty else { return false }
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy != .prohibited && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
        let running = Set(apps.compactMap(\.bundleIdentifier))
        guard let knownKeys = context.preferences.knownMenuBarAgentKeys else {
            rememberExisting(saved, running: running)
            return false
        }

        // 这个值会触发界面刷新，而这里每次定时检查都会运行，所以有事可做时才设置。
        defer {
            if context.isReconciling { context.isReconciling = false }
        }
        let settled = apps.filter { Date().timeIntervalSince($0.launchDate ?? .distantPast) >= Self.creationDelay }
        confirmReserved()
        let previous = positions.baseline ?? saved
        if await registerIcons(of: Set(settled.compactMap(\.bundleIdentifier)), positions: saved) {
            saved = MenuBarAgentLayout.readPositions()
        }
        let known = AgentKeyAliases.current().reading(Set(knownKeys)).union(reservedKeys)
        let newKeys = NewItemPlacement.newKeys(positions: saved, known: known, runningBundleIDs: running)
        guard !newKeys.isEmpty else {
            if !positions.undoSpacerDrift() {
                positions.baseline = saved
            }
            let checked = Set(context.preferences.appsCheckedForNewItems)
            return settled.count == apps.count && checked.isSuperset(of: running)
        }
        context.isReconciling = true
        context.preferences.knownMenuBarAgentKeys = Set(context.preferences.knownMenuBarAgentKeys ?? [])
            .union(saved.keys).subtracting(reservedKeys).sorted()
        await place(newKeys, saved: saved, previous: previous, anchors: anchors)
        return false
    }

    private func place(
        _ newKeys: [String], saved: [String: Int], previous: [String: Int], anchors: MenuBarAgentLayout.ZoneAnchors
    ) async {
        let newApps = Set(newKeys.compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:)))
        guard newApps.count <= NewItemPlacement.maxNewAppsPerPass else {
            context.log(.warning, "同时出现 \(newApps.count) 个新应用图标，疑似系统位置记录被重置，已保持原位")
            return
        }
        context.items = itemList.scan()
        let restored = NewItemPlacement.undoingDrift(in: saved, previous: previous)
        guard let order = orderAtMarker(newKeys, positions: restored, anchors: anchors),
              let changed = positions.write(order, positions: restored, saved: saved) else {
            context.log(.warning, "写入系统菜单栏位置失败，新应用图标保持原位")
            return
        }
        // 这些应用的图标名称与预留时猜的不同，预留的用不上了。
        release(ofApps: Array(newApps))
        if changed > 0 {
            try? await Task.sleep(nanoseconds: Self.liveMoveDelay)
            context.items = itemList.scan()
            if !NewItemPlacement.isApplied(
                items: context.items, positions: MenuBarAgentLayout.readPositions(), isCollapsed: !context.isHiddenExpanded
            ) {
                await restarter.restart()
            }
        }
        context.log(.healed, "已放置新应用图标：\(newApps.sorted().joined(separator: "、"))")
        context.refreshItemsOnly()
    }

    /// 首次运行：现有的图标都是用户原来的布局，不算新图标。
    private func rememberExisting(_ saved: [String: Int], running: Set<String>) {
        var updated = context.preferences
        updated.knownMenuBarAgentKeys = saved.keys.sorted()
        updated.appsCheckedForNewItems = running.union(saved.keys.compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:))).sorted()
        context.preferences = updated
    }

    /// 隐藏区收起时，新应用的图标会直接折叠，要展开再收起一次，系统才会登记它。每个应用只做一次。
    /// - Parameter apps: 启动已久、图标应该已经创建的应用。
    /// - Returns: 展开过时返回 true，位置需要重新读取。
    private func registerIcons(of apps: Set<String>, positions saved: [String: Int]) async -> Bool {
        let due = apps.subtracting(context.preferences.appsCheckedForNewItems)
        // 用户正在看某个分区时先等一等，不要替用户收起。
        guard !due.isEmpty, !context.isHiddenExpanded, !context.isPopupBarVisible else { return false }

        let registered = Set(Set(saved.keys).subtracting(reservedKeys).compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:)))
        let needsReveal = !registered.isSuperset(of: due)
        context.preferences.appsCheckedForNewItems = Set(context.preferences.appsCheckedForNewItems).union(due).sorted()
        guard needsReveal else { return false }

        context.isReconciling = true
        context.statusBar.setExpanded(hidden: true, alwaysHidden: false)
        try? await Task.sleep(nanoseconds: Self.revealDelay)
        confirmReserved()
        context.statusBar.setExpanded(hidden: false, alwaysHidden: false)
        context.syncExpansionPublishedState()
        try? await Task.sleep(nanoseconds: Self.registrationDelay)
        return true
    }

    /// 把图标放到标记处之后的顺序，从右到左。
    private func orderAtMarker(_ keys: [String], positions saved: [String: Int], anchors: MenuBarAgentLayout.ZoneAnchors) -> [String]? {
        let section = context.preferences.newItemsSection
        return NewItemPlacement.order(
            placing: keys,
            layout: context.liveSectionOrderMap()[section] ?? [],
            section: section,
            agentKeys: positions.agentKeys,
            positions: saved,
            anchors: anchors
        )
    }

    // MARK: - 提前预留位置

    /// 应用刚启动、图标还没创建时就存好位置，图标一出现就在标记处，不管应用多晚创建它。
    /// 图标名称与猜测不同的应用，由 `placeIfNeeded` 放置。
    func reserve(for bundleID: String) async {
        let deadline = Date().addingTimeInterval(Self.reservationTimeout)
        while context.isReconciling, Date() < deadline {
            try? await Task.sleep(nanoseconds: Self.reservationRetryDelay)
        }
        guard !context.isReconciling, itemList.hasSeenAll, context.permissions.accessibilityGranted,
              let anchors = spacers.anchors, let knownKeys = context.preferences.knownMenuBarAgentKeys else {
            return
        }
        let saved = MenuBarAgentLayout.readPositions()
        guard !saved.isEmpty,
              let key = NewItemPlacement.keyToReserve(
                bundleID: bundleID, positions: saved, known: AgentKeyAliases.current().reading(Set(knownKeys))
              ),
              let order = orderAtMarker([key], positions: saved, anchors: anchors),
              positions.write(order, positions: saved) != nil else {
            return
        }
        reservedKeys.insert(key)
    }

    /// 图标出现之后，把预留的键记为已知。
    private func confirmReserved() {
        guard !reservedKeys.isEmpty else { return }
        let reservedApps = Set(reservedKeys.compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:)))
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map(reservedApps.contains) == true }
        let visiblePIDs = Set(AccessibilityItems.readVisible(of: Set(apps.map(\.processIdentifier))).map(\.pid))
        let shown = Set(apps.filter { visiblePIDs.contains($0.processIdentifier) }.compactMap(\.bundleIdentifier))
        guard !shown.isEmpty else { return }

        let keys = reservedKeys(ofApps: shown)
        reservedKeys.subtract(keys)
        var updated = context.preferences
        updated.knownMenuBarAgentKeys = Set(updated.knownMenuBarAgentKeys ?? []).union(keys).sorted()
        updated.appsCheckedForNewItems = Set(updated.appsCheckedForNewItems).union(shown).sorted()
        context.preferences = updated
        context.log(.healed, "已放置新应用图标：\(shown.sorted().joined(separator: "、"))")
        context.refreshItemsOnly()
    }

    /// 应用没有显示图标就退出时，删掉为它预留的位置。
    func release(ofApps bundleIDs: [String]) {
        let keys = reservedKeys(ofApps: Set(bundleIDs))
        guard !keys.isEmpty else { return }
        reservedKeys.subtract(keys)
        MenuBarAgentLayout.removePositions(keys)
    }

    func releaseAll() {
        MenuBarAgentLayout.removePositions(reservedKeys)
    }

    private func reservedKeys(ofApps bundleIDs: Set<String>) -> Set<String> {
        reservedKeys.filter { MenuBarAgentLayout.bundleID(ofStatusKey: $0).map(bundleIDs.contains) == true }
    }
}
