import BarTidyCore

/// macOS 27：一次改写所有位置来应用草稿和归位，折叠在 « 里的图标也能移动。
@MainActor
final class HostedLayoutWriter {
    /// 应用草稿时，认错图标的键后最多再试几次。
    private static let maxApplyAttempts = 4

    private unowned let context: any MenuBarContext
    private let spacers: HostedSpacerLayout
    private let itemList: HostedItemList
    private let positions: AgentPositions
    private let restarter: AgentRestarter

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

    // MARK: - 应用草稿

    func applyDraft() async {
        guard let anchors = spacers.anchors else { return }
        context.isReconciling = true
        defer {
            context.isReconciling = false
            context.applyProgressText = nil
        }
        context.applyProgressText = context.t(.progressPreparing)

        // 中途的扫描可能把草稿同步成只应用了一半的布局，所以先存一份。
        let wanted = context.draftOrder
        var agentKeys: [String: String] = [:]
        var changed = 0
        for attempt in 1...Self.maxApplyAttempts {
            agentKeys = positions.agentKeys
            let saved = MenuBarAgentLayout.readPositions()
            let order = MenuBarAgentLayout.order(
                draft: wanted, agentKeys: agentKeys, anchors: anchors, toggleKey: spacers.toggleKey, positions: saved
            )
            guard let written = positions.write(order, positions: saved) else {
                context.log(.warning, "写入系统菜单栏位置失败，布局未应用")
                return
            }
            changed += written
            if written > 0 {
                await restarter.restart(ignoringCooldown: attempt > 1)
            }
            try? await Task.sleep(nanoseconds: HostedItemList.settleDelay)

            // 有的图标不确定用的是哪个键，要看它最后落在哪里；认错了就再移一次。
            let uncertain = context.items.filter { !$0.alternateAgentKeys.isEmpty }.map(\.identity.persistenceKey)
            guard written > 0, !uncertain.isEmpty else { break }
            await scanWithZonesOpen()
            let found = positions.agentKeys
            guard uncertain.contains(where: { found[$0] != agentKeys[$0] }) else { break }
        }

        context.items = itemList.scan()
        reportResult(wanted: wanted, agentKeys: agentKeys, changed: changed)
        context.syncDraftFromLive(force: true)
    }

    private func reportResult(wanted: [MenuBarSection: [String]], agentKeys: [String: String], changed: Int) {
        let misplaced = context.items.filter { item in
            agentKeys[item.identity.persistenceKey] != nil
                && wanted[item.currentSection]?.contains(item.identity.persistenceKey) == false
        }
        let unmovable = wanted.values.joined().filter { $0 != NewItemPlacement.markerKey && agentKeys[$0] == nil }.count
        if misplaced.isEmpty {
            context.log(.healed, "布局应用完成（改写 \(changed) 个系统位置）")
        } else {
            context.log(.warning, "布局应用后仍有 \(misplaced.count) 个图标不在目标分区：\(misplaced.map(\.displayName).joined(separator: "、"))")
        }
        if unmovable > 0 {
            context.log(.warning, "\(unmovable) 个图标没有系统位置记录，无法移动")
        }
    }

    /// 展开所有分区，连同间隔器一起扫描，再恢复原来的展开状态。
    private func scanWithZonesOpen() async {
        let (wasHiddenExpanded, wasAlwaysHiddenExpanded) = (context.isHiddenExpanded, context.isAlwaysHiddenExpanded)
        context.statusBar.setExpanded(hidden: true, alwaysHidden: context.preferences.alwaysHiddenEnabled, forMovingAnchor: true)
        try? await Task.sleep(nanoseconds: HostedItemList.settleDelay)
        context.items = itemList.scan()
        context.statusBar.setExpanded(hidden: wasHiddenExpanded, alwaysHidden: wasAlwaysHiddenExpanded)
        context.syncExpansionPublishedState()
    }

    // MARK: - 归位

    /// 菜单栏太满而折叠、但分区没错的图标不动。没有规则的也不动：新图标由 `NewItemPlacer` 放置，
    /// 其余的系统会记住用户放的位置。
    func carryOut(_ plan: ReconcilePlan, trigger: String, capturesPreviews: Bool) async {
        let pending = plan.actions.filter {
            $0.item.currentSection != $0.destination && $0.item.menuBarAgentKey != nil
                && context.preferences.explicitRule(for: $0.item.identity) != nil
        }
        if !pending.isEmpty, context.permissions.layoutAccessGranted, let anchors = spacers.anchors {
            await move(pending, anchors: anchors, trigger: trigger)
        }
        if capturesPreviews {
            await context.performPreviewRefresh()
        } else {
            context.syncDraftFromLive(force: false)
        }
    }

    private func move(_ actions: [ReconcileAction], anchors: MenuBarAgentLayout.ZoneAnchors, trigger: String) async {
        let saved = MenuBarAgentLayout.readPositions()
        let moves = Dictionary(
            actions.compactMap { action in action.item.menuBarAgentKey.map { ($0, action.destination) } },
            uniquingKeysWith: { first, _ in first }
        )
        // 按已保存的全部键排序：分区里别的图标启动后还没出现过时，图标也能紧挨着间隔器。
        guard let order = MenuBarAgentLayout.order(moving: moves, in: AgentPositions.order(of: saved), anchors: anchors),
              let changed = positions.write(order, positions: saved) else {
            context.log(.warning, "[\(trigger)] 写入系统菜单栏位置失败，本次归位跳过")
            return
        }
        if changed > 0 {
            await restarter.restart()
        }
        try? await Task.sleep(nanoseconds: HostedItemList.settleDelay)
        context.items = itemList.scan()
        actions.forEach { record($0, trigger: trigger) }
    }

    private func record(_ action: ReconcileAction, trigger: String) {
        let item = action.item
        let live = context.items.first { $0.identity == item.identity }
        if let live, live.currentSection == action.destination {
            context.reconciler.recordMoveOutcome(for: item.identity, outcome: .moved(newFrame: live.frame))
            let isRescue = action.reason == .rescuedRelaunchedApp
            context.log(isRescue ? .healed : .info, "[\(trigger)] \(isRescue ? "自动捞回" : "已归位") \(item.displayName) → \(action.destination.displayTitle)")
        } else {
            context.reconciler.recordMoveOutcome(for: item.identity, outcome: .failedDidNotMove(before: item.frame, after: live?.frame ?? item.frame))
            context.log(.warning, "[\(trigger)] \(item.displayName) 未能移到\(action.destination.displayTitle)，已加入退避重试队列")
        }
    }
}
