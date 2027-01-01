import CoreGraphics
import BarTidyCore

/// macOS 14–26：展开所有分区，逐个 ⌘ 拖动图标，收起后再检查一遍。
@MainActor
final class WindowLayoutWriter {
    /// 图标与邻居相距不超过这些距离时，算作已经挨着。
    private static let maxNeighborOverlap: CGFloat = 4
    private static let maxNeighborDistance: CGFloat = 10
    /// 落点离邻居左边缘的距离，以及离屏幕左边缘的最小距离。
    private static let dropInset: CGFloat = 4
    private static let minScreenInset: CGFloat = 16

    private unowned let context: any MenuBarContext
    private let zoneItems: ZoneItems
    private let itemList: WindowItemList
    private let mover: WindowZoneMover

    private var statusBar: StatusBarController { context.statusBar }

    init(context: any MenuBarContext, zoneItems: ZoneItems, itemList: WindowItemList, mover: WindowZoneMover) {
        self.context = context
        self.zoneItems = zoneItems
        self.itemList = itemList
        self.mover = mover
    }

    // MARK: - 应用草稿

    func applyDraft() async {
        let steps = LayoutDiffPlanner.planMinimalMoves(
            liveSections: context.liveSectionOrderMap(),
            draftSections: context.draftOrder,
            immovableKeys: Set(context.items.filter { $0.isSystemImmovable }.map { $0.identity.persistenceKey })
        )
        guard !steps.isEmpty else {
            context.hasPendingDraftChanges = false
            context.log(.info, "菜单栏已与目标布局一致，无需移动")
            return
        }
        // 移动前先记下每个图标的窗口，同一应用开了多个实例时，重新扫描也不会认错。
        let windowIDs = Dictionary(
            context.items.map { ($0.identity.persistenceKey, $0.windowID) },
            uniquingKeysWith: { first, _ in first }
        )

        context.isReconciling = true
        defer {
            context.isReconciling = false
            context.applyProgressText = nil
        }
        let prevHidden = context.isHiddenExpanded
        let prevAlways = context.isAlwaysHiddenExpanded
        context.applyProgressText = context.t(.progressPreparing)
        statusBar.setExpanded(hidden: true, alwaysHidden: context.preferences.alwaysHiddenEnabled, forMovingAnchor: true)
        context.syncExpansionPublishedState()
        await itemList.waitForSpacers(atLeast: 250_000_000)

        let moves = await dragIcons(steps, windowIDs: windowIDs)
        if context.permissions.screenRecordingGranted {
            await context.captureIcons(of: itemList.scan())
        }

        statusBar.setExpanded(hidden: false, alwaysHidden: false)
        await itemList.waitForSpacers(atLeast: 200_000_000)
        let failedCount = await finish(moves)

        statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
        context.syncExpansionPublishedState()
        if prevHidden || prevAlways {
            await itemList.waitForSpacers(atLeast: 200_000_000)
        }
        context.items = itemList.scan()
        context.syncDraftFromLive(force: true)
        if failedCount == 0 {
            context.log(.healed, "布局应用完成（共处理 \(steps.count) 步调整）")
        } else {
            context.log(.warning, "布局应用未完成（共 \(steps.count) 步，\(failedCount) 步未生效），可再次点击应用重试")
        }
    }

    private func dragIcons(_ steps: [LayoutMoveStep], windowIDs: [String: CGWindowID]) async -> [WindowZoneMover.Move] {
        func find(_ key: String, in items: [MenuBarItemSnapshot]) -> MenuBarItemSnapshot? {
            windowIDs[key].flatMap { id in items.first { $0.windowID == id } }
                ?? items.first { $0.identity.persistenceKey == key }
        }

        let plannedItems = context.items
        var moves: [WindowZoneMover.Move] = []
        for (index, step) in steps.enumerated() {
            context.applyProgressText = context.tf(.progressApplyingFormat, index + 1, steps.count)
            let geometry = zoneItems.geometry()
            let liveItems = itemList.scanMovable()
            let neighbor = step.beforeItemKey.flatMap { find($0, in: liveItems) }
            let plannedNeighbor = step.beforeItemKey.flatMap { find($0, in: plannedItems) }
            guard SectionClassifier.isGeometryConsistent(geometry),
                  let liveItem = find(step.itemKey, in: liveItems),
                  neighbor != nil || plannedNeighbor == nil else {
                // 图标或它的邻居被应用菜单盖住了，留给 `finish` 移动。
                if let item = find(step.itemKey, in: plannedItems) {
                    moves.append(.init(item: item, section: step.destinationSection, neighborID: plannedNeighbor?.windowID, dragOutcome: nil))
                }
                continue
            }

            // 没有落点说明图标看起来已经到位，由 `finish` 确认。
            var outcome = IconMoveOutcome.moved(newFrame: liveItem.frame)
            if let point = dropPoint(for: liveItem, in: step.destinationSection, neighbor: neighbor, liveItems: liveItems, geometry: geometry) {
                outcome = await mover.drag(liveItem, to: point, screenBounds: geometry.screenBounds)
            }
            moves.append(.init(item: liveItem, section: step.destinationSection, neighborID: neighbor?.windowID, dragOutcome: outcome))
        }
        return moves
    }

    /// - Returns: 图标已经到位时为 nil。
    private func dropPoint(
        for item: MenuBarItemSnapshot,
        in section: MenuBarSection,
        neighbor: MenuBarItemSnapshot?,
        liveItems: [MenuBarItemSnapshot],
        geometry: SpacerGeometry
    ) -> CGPoint? {
        if let neighbor, !neighbor.isOffscreen {
            if item.currentSection == section,
               item.frame.maxX <= neighbor.frame.minX + Self.maxNeighborOverlap,
               neighbor.frame.minX - item.frame.maxX <= Self.maxNeighborDistance {
                return nil
            }
            let x = max(geometry.screenBounds.minX + Self.minScreenInset, neighbor.frame.minX - Self.dropInset)
            return CGPoint(x: x, y: neighbor.frame.midY)
        }
        if item.currentSection == section && !item.isOffscreen {
            return SectionClassifier.intraSectionRightmostDropPoint(
                for: section, movingWindowID: item.windowID, liveItems: liveItems, geometry: geometry
            )
        }
        return SectionClassifier.dropPoint(for: section, geometry: geometry)
    }

    /// - Returns: 没有到位的图标数。
    private func finish(_ moves: [WindowZoneMover.Move]) async -> Int {
        var failedCount = 0
        for move in moves {
            let outcome = await mover.finish(move)
            context.reconciler.recordMoveOutcome(for: move.item.identity, outcome: outcome)
            if case .moved = outcome {
                context.log(.info, "已应用：\(move.item.displayName) → \(move.section.displayTitle)")
            } else {
                failedCount += 1
                context.log(.warning, "移动 \(move.item.displayName) 未完全生效：\(outcome)")
            }
        }
        return failedCount
    }

    // MARK: - 归位

    func carryOut(_ plan: ReconcilePlan, trigger: String, rescueOnly: Bool, capturesPreviews: Bool) async {
        if rescueOnly {
            plan.actions.forEach { context.reconciler.recordRescueAttempt(for: $0.item.identity) }
        }
        let prevHidden = context.isHiddenExpanded
        let prevAlways = context.isAlwaysHiddenExpanded
        if plan.needsTemporaryExpand {
            statusBar.setExpanded(hidden: true, alwaysHidden: context.preferences.alwaysHiddenEnabled, forMovingAnchor: true)
            await itemList.waitForSpacers(atLeast: 240_000_000)
        }

        let moves = await dragIcons(plan.actions, trigger: trigger)
        if capturesPreviews && context.permissions.screenRecordingGranted {
            await context.captureIcons(of: itemList.scan())
        }

        if plan.needsTemporaryExpand {
            statusBar.setExpanded(hidden: false, alwaysHidden: false)
            await itemList.waitForSpacers(atLeast: 180_000_000)
        }
        for (action, move) in moves {
            let outcome = await mover.finish(move)
            context.reconciler.recordMoveOutcome(for: move.item.identity, outcome: outcome)
            log(outcome, of: action, name: move.item.displayName, trigger: trigger)
        }

        if plan.needsTemporaryExpand {
            statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
            context.syncExpansionPublishedState()
            if prevHidden || prevAlways {
                await itemList.waitForSpacers(atLeast: 180_000_000)
            }
        }
        context.items = itemList.scan()
        context.syncDraftFromLive(force: false)
    }

    private func dragIcons(_ actions: [ReconcileAction], trigger: String) async -> [(action: ReconcileAction, move: WindowZoneMover.Move)] {
        // 这里找不到的图标被应用菜单盖住了，或者在间隔器的另一侧，留给 `finish` 移动。
        let draggable = SectionClassifier.isGeometryConsistent(zoneItems.geometry())
            ? Dictionary(itemList.scanMovable().map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
            : [:]
        var moves: [(action: ReconcileAction, move: WindowZoneMover.Move)] = []
        for action in actions {
            guard let liveItem = draggable[action.item.identity] else {
                moves.append((action, .init(item: action.item, section: action.destination, dragOutcome: nil)))
                continue
            }
            // 每移动一个图标，间隔器都会跟着动，所以每次重新读位置。
            let geometry = zoneItems.geometry()
            guard SectionClassifier.isGeometryConsistent(geometry) else {
                context.log(.warning, "[\(trigger)] 隔板几何异常，提前结束本次归位")
                break
            }
            guard let point = SectionClassifier.dropPoint(for: action.destination, geometry: geometry) else {
                continue
            }
            let outcome = await mover.drag(liveItem, to: point, screenBounds: geometry.screenBounds)
            moves.append((action, .init(item: liveItem, section: action.destination, dragOutcome: outcome)))
        }
        return moves
    }

    private func log(_ outcome: IconMoveOutcome, of action: ReconcileAction, name: String, trigger: String) {
        switch outcome {
        case .moved:
            let isRescue = action.reason == .rescuedRelaunchedApp
            context.log(isRescue ? .healed : .info, "[\(trigger)] \(isRescue ? "自动捞回" : "已归位") \(name) → \(action.destination.displayTitle)")
        case .skippedUserInteracting:
            context.log(.info, "[\(trigger)] 检测到用户正在操作鼠标，稍后重试归位 \(name)")
        case .failedDidNotMove:
            context.log(.warning, "[\(trigger)] \(name) 未响应 ⌘+拖拽，已加入退避重试队列")
        default:
            context.log(.warning, "[\(trigger)] 移动 \(name) 返回状态：\(outcome)")
        }
    }
}
