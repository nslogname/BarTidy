import BarTidyCore

/// macOS 27：图标的顺序由 MenuBarAgent 保存的位置决定，这里是唯一改写顺序的地方。
///
/// 系统会在用户拖动、图标增减时自行重新编号，可能把图标换到间隔器的另一侧，所以还要记住之前的位置，以便改回。
@MainActor
final class AgentPositions {
    private unowned let context: any MenuBarContext
    private let spacers: HostedSpacerLayout
    private let itemList: HostedItemList

    /// 现有图标都在原位时的位置，用来找出被系统换了分区的图标。
    var baseline: [String: Int]?
    /// 用户开始拖动前的位置。
    private var beforeDrag: [String: Int]?

    init(context: any MenuBarContext, spacers: HostedSpacerLayout, itemList: HostedItemList) {
        self.context = context
        self.spacers = spacers
        self.itemList = itemList
    }

    /// 已保存的全部键，从右到左。
    static func order(of positions: [String: Int]) -> [String] {
        MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions)
    }

    /// 每个图标对应的键，按持久键查。
    var agentKeys: [String: String] {
        Dictionary(
            context.items.compactMap { item in item.menuBarAgentKey.map { (item.identity.persistenceKey, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// 改写位置，让图标按 `order` 排列。时钟和控制中心保持不动。
    /// - Parameters:
    ///   - order: 想要的顺序，从右到左。
    ///   - positions: 计算新位置的依据。
    ///   - saved: 系统现在保存的位置，与 `positions` 不同时传入。
    /// - Returns: 改写了几个位置；没能写进去时为 nil。
    func write(_ order: [String], positions: [String: Int], saved: [String: Int]? = nil) -> Int? {
        let fixed = Set(context.items.filter(\.isSystemImmovable).compactMap(\.menuBarAgentKey))
        let alternates = Dictionary(
            context.items.compactMap { item in item.menuBarAgentKey.map { ($0, item.alternateAgentKeys) } },
            uniquingKeysWith: { first, _ in first }
        )
        let order = MenuBarAgentLayout.order(order, placingFillSpacers: spacers.fillSpacerKeys)
        let slots = MenuBarAgentLayout.order(order, keepingTogether: alternates, positions: positions).map {
            MenuBarAgentLayout.Slot(key: $0, position: positions[$0], isFixed: fixed.contains($0))
        }
        let target = positions.merging(MenuBarAgentLayout.plannedPositions(for: slots)) { _, new in new }
        let updates = target.filter { $0.value != (saved ?? positions)[$0.key] }
        guard MenuBarAgentLayout.writePositions(updates) else { return nil }
        baseline = MenuBarAgentLayout.readPositions()
        return updates.count
    }

    /// 补位间隔器放进菜单栏之前，确保它的位置紧挨着对应的分区间隔器。
    func saveFillSpacer(besideSpacer spacerKey: String) -> Bool {
        let positions = MenuBarAgentLayout.readPositions()
        guard positions[spacerKey] != nil else { return false }
        let order = Self.order(of: positions)
        return MenuBarAgentLayout.order(order, placingFillSpacers: spacers.fillSpacerKeys) == order
            || write(order, positions: positions) != nil
    }

    // MARK: - 改回被系统换了分区的图标

    /// 系统重新编号后，没有移动过的图标可能越过隐藏区的间隔器，这里把它们放回去。
    /// - Returns: 没有需要放回的图标时返回 false。
    @discardableResult
    func undoSpacerDrift() -> Bool {
        // 拖动期间，越过间隔器是用户有意为之。
        guard !context.isMenuBarDragActive, beforeDrag == nil, let baseline, let anchors = spacers.anchors else {
            return false
        }
        let saved = MenuBarAgentLayout.readPositions()
        guard let target = NewItemPlacement.undoingSpacerDrift(in: saved, previous: baseline, anchors: anchors) else {
            return false
        }
        if write(target.order, positions: target.positions, saved: saved) == nil {
            context.log(.warning, "写入系统菜单栏位置失败，部分隐藏图标可能露在外面")
        } else {
            context.log(.healed, "系统重新编号了菜单栏图标，已把隐藏图标放回原分区")
        }
        Task { [itemList] in await itemList.rescan() }
        return true
    }

    /// 连续拖动几次时，只记第一次之前的位置。
    func rememberBeforeDrag() {
        if beforeDrag == nil {
            beforeDrag = MenuBarAgentLayout.readPositions()
        }
    }

    /// 放下图标时，系统只给菜单栏里的图标重新编号，没有运行的应用可能因此换了分区。
    /// - Parameter present: 此刻的图标，它们的新分区就是用户想要的。
    func restoreAfterDrop(present: [MenuBarItemSnapshot]) {
        guard let beforeDrag, let anchors = spacers.anchors else { return }
        let positions = MenuBarAgentLayout.readPositions()
        let presentKeys = present.compactMap(\.menuBarAgentKey) + present.flatMap(\.alternateAgentKeys)
        let moves = ManualMoves.drifted(
            previous: beforeDrag, current: positions, present: Set(presentKeys).union([spacers.toggleKey].compactMap { $0 }), anchors: anchors
        )
        guard !moves.isEmpty else { return }
        let order = MenuBarAgentLayout.order(moving: moves, in: Self.order(of: positions), anchors: anchors)
        if order.flatMap({ write($0, positions: positions) }) == nil {
            context.log(.warning, "写入系统菜单栏位置失败，\(moves.count) 个未运行应用的图标可能换了分区")
        }
    }

    func forgetDrag() {
        beforeDrag = nil
        if baseline != nil {
            // 用户刚移过间隔器的图标不算被系统换了分区。
            baseline = MenuBarAgentLayout.readPositions()
        }
    }
}
