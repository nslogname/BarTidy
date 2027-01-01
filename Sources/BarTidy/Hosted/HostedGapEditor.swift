import BarTidyCore

/// macOS 27：在图标之间增删间隔。每个间隔是 BarTidy 的一个空白状态项。
@MainActor
final class HostedGapEditor: GapEditing {
    /// 系统稍后才给新的或改过宽度的间隔排好位置，在那之前读到的不准。
    private static let settleDelay: Duration = .milliseconds(500)

    private unowned let context: any MenuBarContext
    private let spacers: HostedSpacerLayout
    private let positions: AgentPositions
    private var settleTask: Task<Void, Never>?

    init(context: any MenuBarContext, spacers: HostedSpacerLayout, positions: AgentPositions) {
        self.context = context
        self.spacers = spacers
        self.positions = positions
    }

    /// 放到显示区最左端，菜单栏和草稿同时更新。
    func addGap() {
        guard !context.isReconciling, let anchors = spacers.anchors else { return }
        let gap = MenuBarGap()
        let saved = MenuBarAgentLayout.readPositions()
        // 先存位置再创建状态项，它一出现就在该在的地方。
        guard let key = spacers.agentKey(of: gap),
              let order = MenuBarAgentLayout.order(moving: [key: .shown], in: AgentPositions.order(of: saved), anchors: anchors),
              positions.write(order, positions: saved) != nil else {
            context.log(.warning, "写入系统菜单栏位置失败，未添加间隔")
            return
        }
        var updated = context.preferences
        updated.gaps.append(gap)
        updated.itemRules[gap.persistenceKey] = .shown
        context.preferences = updated
        context.refreshItemsOnly()
        if context.hasPendingDraftChanges, let first = context.draftOrder[.shown]?.first(where: { $0 != gap.persistenceKey }) {
            context.moveDraftItem(key: gap.persistenceKey, toSection: .shown, beforeKey: first)
        }
    }

    func removeGap(_ gap: MenuBarGap) {
        guard !context.isReconciling else { return }
        var updated = context.preferences
        updated.gaps.removeAll { $0.id == gap.id }
        updated.itemRules[gap.persistenceKey] = nil
        updated.sectionOrder = updated.sectionOrder.mapValues { $0.filter { $0 != gap.persistenceKey } }
        context.preferences = updated
        if let key = spacers.agentKey(of: gap) {
            MenuBarAgentLayout.removePositions([key])
        }
        context.refreshItemsOnly()
    }

    func sync() {
        spacers.syncGaps(context.preferences.gaps)
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: Self.settleDelay)
            guard !Task.isCancelled else { return }
            self?.context.refreshItemsOnly()
        }
    }

    func stop() {
        settleTask?.cancel()
    }
}
