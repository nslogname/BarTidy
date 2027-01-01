import AppKit
import BarTidyCore

/// macOS 27：间隔器最宽只能到半个屏幕，再宽会被系统丢弃。收起时它连同左边的图标一起折叠进 «。
///
/// 每改一个间隔器，MenuBarAgent 都会立刻重排一次，所以展开和收起要分步做，否则隐藏的图标会从最左边闪过。
@MainActor
final class HostedSpacerLayout: SpacerLayout {
    /// 离半个屏幕的宽度上限留一点余量。
    private static let widthLimitMargin: CGFloat = 8
    /// 27.3 上实测：刘海到 956.5 为止，图标在 x = 1002 还留在菜单栏，到 998 就折叠了。
    private static let overflowMargin: CGFloat = 44
    /// ••• 自己也被折叠、量不到系统边距时的估计值。
    private static let fallbackItemPadding: CGFloat = 32
    /// MenuBarAgent 排好一次改动需要的时间。
    private static let layoutDelay: TimeInterval = 0.02
    /// 新间隔器迟迟不出现时，最多等几次就继续。
    private nonisolated static let layoutAttempts = 8

    /// 补位间隔器的名称，按它跟随的分区间隔器查。
    private static let fillSpacerAutosaveNames = [
        ZoneItems.hiddenSpacerAutosaveName: "BarTidy.FillSpacer",
        ZoneItems.alwaysHiddenSpacerAutosaveName: "BarTidy.AlwaysHiddenFillSpacer"
    ]

    /// 展开时移除隐藏区的间隔器，而不是缩窄它。可用 `removeHiddenSpacerWhenExpanded` 关闭。
    private static let removesHiddenSpacerWhenExpanded =
        UserDefaults.standard.object(forKey: "removeHiddenSpacerWhenExpanded") as? Bool ?? true

    private let items: ZoneItems
    /// 分区间隔器左边的第二道间隔器，按分区间隔器的名称查，只在需要时放进菜单栏。
    private var fillSpacers: [String: NSStatusItem] = [:]
    /// 隐藏区展开或收起过程中补位间隔器的长度；不需要时为 nil。
    private var fillGuardLength: CGFloat?
    /// 这时它在菜单栏里占的宽度。
    private var fillGuardWidth: CGFloat = 0
    /// 只展开隐藏区时，始终隐藏区的间隔器要窄这么多；不留这点空间，收起时 « 会闪一下。
    private var alwaysHiddenSpareWidth: CGFloat = 0
    private var gapItems: [String: NSStatusItem] = [:]

    /// 隐藏区的间隔器即将按保存的位置放回菜单栏。
    var onHiddenSpacerWillReturn: (() -> Void)?
    /// 补位间隔器即将放进菜单栏，参数是它跟随的间隔器的键；返回是否已经给它存好位置。
    var onFillSpacerWillAppear: ((_ spacerKey: String) -> Bool)?

    init(items: ZoneItems) {
        self.items = items
    }

    func prepare() {
        MenuBarAgentLayout.adoptOwnPositions(item: ZoneItems.hiddenSpacerAutosaveName)
    }

    // MARK: - 展开与收起

    func apply() {
        let isFilled = fillSpacers[ZoneItems.hiddenSpacerAutosaveName] != nil
        guard hasScreenWithoutNotch, !items.isMovingAnchorActive, items.isHiddenExpanded == isFilled else {
            finish()
            return
        }
        if items.isHiddenExpanded {
            expandInSteps()
        } else {
            collapseInSteps()
        }
    }

    /// 折叠的图标从 « 的位置滑出来，而 « 紧挨着最左边放得下的间隔器。所以先缩窄隐藏区的间隔器，只让补位间隔器折叠，
    /// « 就离 ••• 最近；再移除补位间隔器，图标出现在旁边；最后移除隐藏区的间隔器，图标只滑一小段。
    private func expandInSteps() {
        guard let hiddenSpacer = items.hiddenSpacer, let widths = measureStepWidths() else {
            finish()
            return
        }
        hiddenSpacer.length = widths.shortSpacer
        whenLaidOut(slotWidth: widths.shortSpacer + widths.padding) { [weak self] in
            // 等待期间用户可能又收起了。
            guard let self, self.items.isHiddenExpanded else { return }
            self.setFillSpacer(besideSpacer: ZoneItems.hiddenSpacerAutosaveName, length: nil)
            self.whenLaidOut(slotWidth: nil) { [weak self] in
                self?.finish()
            }
        }
    }

    /// 隐藏区的间隔器放回来之前，补位间隔器只占它左边的空位，图标就在原位附近消失。
    private func collapseInSteps() {
        guard items.hiddenSpacer.map({ $0.length <= ZoneItems.expandedSpacerLength }) ?? true else {
            finish()
            return
        }
        onHiddenSpacerWillReturn?()
        setFillSpacer(besideSpacer: ZoneItems.hiddenSpacerAutosaveName, length: fillGuardLength)
        whenLaidOut(slotWidth: fillGuardLength == nil ? nil : fillGuardWidth) { [weak self] in
            guard let self else { return }
            self.applyZoneSpacers()
            let hiddenSpacerWidth = self.items.isHiddenExpanded ? nil : self.collapsedLength(for: self.items.toggle) + self.itemPadding
            self.whenLaidOut(slotWidth: hiddenSpacerWidth) { [weak self] in
                self?.finish()
            }
        }
    }

    func releaseAll() {
        items.hiddenSpacer?.length = 0
        fillSpacers.values.forEach { $0.length = 0 }
        items.alwaysHiddenSpacer?.length = 0
    }

    /// 没有刘海、图标又少时，半个屏幕宽的间隔器左边还有空位，隐藏的图标会露出来，所以再放一个补上。
    /// 图标多时也保留它，否则几个应用同时退出时隐藏的图标会闪现。
    func syncFillSpacers() {
        setFillSpacer(
            besideSpacer: ZoneItems.hiddenSpacerAutosaveName,
            length: hasScreenWithoutNotch && !items.isHiddenExpanded ? collapsedLength(for: items.toggle) : nil
        )
        setFillSpacer(
            besideSpacer: ZoneItems.alwaysHiddenSpacerAutosaveName,
            length: hasScreenWithoutNotch && !items.isAlwaysHiddenExpanded && items.alwaysHiddenSpacer != nil
                ? collapsedLength(for: items.toggle) : nil
        )
    }

    private func finish() {
        if !items.isHiddenExpanded {
            alwaysHiddenSpareWidth = 0
        }
        applyZoneSpacers()
        syncFillSpacers()
    }

    private func applyZoneSpacers() {
        if Self.removesHiddenSpacerWhenExpanded {
            syncHiddenSpacerPresence()
        }
        // 用户 ⌘ 拖动图标时总是显示分隔线，不然分不清分区。
        let showsDivider = items.showsZoneDividers || items.isMovingAnchorActive
        items.apply(
            to: items.hiddenSpacer, isExpanded: items.isHiddenExpanded,
            collapsedLength: collapsedLength(for: items.hiddenSpacer), showsDivider: showsDivider
        )
        items.apply(
            to: items.alwaysHiddenSpacer, isExpanded: items.isAlwaysHiddenExpanded,
            collapsedLength: collapsedLength(for: items.alwaysHiddenSpacer) - alwaysHiddenSpareWidth, showsDivider: showsDivider
        )
    }

    /// 只有用户展开时才移除间隔器；移动图标要读它的位置，画分隔线也要用它。
    private func syncHiddenSpacerPresence() {
        if items.isHiddenExpanded && !items.isMovingAnchorActive && !items.showsZoneDividers {
            items.removeHiddenSpacer()
        } else if items.hiddenSpacer == nil {
            onHiddenSpacerWillReturn?()
            items.putHiddenSpacer()
        }
    }

    /// 收起状态下量出分步展开要用的宽度，也记下之后收起时要用的。
    /// - Returns: 隐藏区间隔器缩窄后的长度，和系统加的边距；••• 不可见时为 nil。
    private func measureStepWidths() -> (shortSpacer: CGFloat, padding: CGFloat)? {
        guard let toggle = items.toggleFrame, let leadingEdge = items.leadingEdge else {
            (fillGuardLength, fillGuardWidth, alwaysHiddenSpareWidth) = (nil, 0, 0)
            return nil
        }
        let padding = itemPadding
        let slotWidth = collapsedLength(for: items.toggle) + padding
        let spacerEdge = HostedMenuBarReader.readBarLayout().slots.first { $0.width >= slotWidth - 1 }?.minX ?? toggle.minX - slotWidth
        let room = spacerEdge - leadingEdge
        // 最窄的图标也要占一份边距，所以空位小于它时什么也放不下。
        fillGuardLength = room > padding ? max(0, room - 2 * padding + Self.widthLimitMargin) : nil
        fillGuardWidth = fillGuardLength.map { $0 + padding } ?? 0
        // 始终隐藏区的间隔器和它的补位间隔器，合起来超过屏幕左边缘就够了。
        let screenEdge = items.toggle?.button?.window?.screen?.frame.minX ?? 0
        let neededWidth = spacerEdge - screenEdge + Self.overflowMargin
        alwaysHiddenSpareWidth = fillGuardLength == nil ? 0 : max(0, slotWidth - neededWidth)
        // 比空位多出一点，补位间隔器就放不下了。
        return (max(ZoneItems.expandedSpacerLength, room + Self.overflowMargin - padding), padding)
    }

    /// 等 MenuBarAgent 排好上一次改动后执行 `action`。
    /// - Parameter slotWidth: 不为 nil 时，还要等菜单栏里出现这么宽的格子，新间隔器有时出现得慢。
    private func whenLaidOut(slotWidth: CGFloat?, attemptsLeft: Int = layoutAttempts, _ action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.layoutDelay) { [weak self] in
            guard let self else { return }
            let isLaidOut = slotWidth.map { width in
                HostedMenuBarReader.readBarLayout().slots.contains { abs($0.width - width) <= 1 }
            } ?? true
            if isLaidOut || attemptsLeft <= 1 {
                action()
            } else {
                self.whenLaidOut(slotWidth: slotWidth, attemptsLeft: attemptsLeft - 1, action)
            }
        }
    }

    /// - Parameter length: 为 nil 时移除。
    private func setFillSpacer(besideSpacer spacerName: String, length: CGFloat?) {
        guard let length else {
            fillSpacers.removeValue(forKey: spacerName).map(items.remove)
            return
        }
        if let spacer = fillSpacers[spacerName] {
            spacer.length = length
        } else if let name = Self.fillSpacerAutosaveNames[spacerName], let key = agentKey(ofItem: spacerName),
                  onFillSpacerWillAppear?(key) == true {
            fillSpacers[spacerName] = items.makeSpacer(named: name, length: length)
        }
    }

    // MARK: - 宽度与位置

    var toggleSlotFrame: CGRect? { items.toggleFrame }

    /// 27 会提前一点折叠，给 « 留位置。
    var leadingEdge: CGFloat? { items.leadingEdge.map { $0 + Self.overflowMargin } }

    /// 收起的间隔器可能折叠在 « 里，位置说明不了剩余空间。
    var hiddenSpacerWindowFrame: CGRect? { nil }

    /// 隐藏区的间隔器展开后不在菜单栏里，除非要画分隔线；始终隐藏区的一直在。
    func openedSpacerWidth(includingAlwaysHidden: Bool) -> CGFloat {
        let staysInBar = items.showsZoneDividers || !Self.removesHiddenSpacerWhenExpanded
        let count: CGFloat = (staysInBar ? 1 : 0) + (includingAlwaysHidden ? 1 : 0)
        return count == 0 ? 0 : count * (ZoneItems.expandedSpacerLength + itemPadding)
    }

    private var hasScreenWithoutNotch: Bool {
        NSScreen.screens.contains { $0.auxiliaryTopRightArea == nil }
    }

    /// 在状态项所在的屏幕上，刚好不超过系统上限的宽度。
    private func collapsedLength(for item: NSStatusItem?) -> CGFloat {
        guard let screen = item?.button?.window?.screen ?? NSScreen.main else { return ZoneItems.collapsedSpacerLength }
        let limit = (screen.frame.width / 2).rounded(.down) - Self.widthLimitMargin - itemPadding
        return min(ZoneItems.collapsedSpacerLength, limit)
    }

    /// MenuBarAgent 给每个图标加的边距，从 ••• 的格子量出来。
    private var itemPadding: CGFloat {
        guard let toggle = items.toggleFrame,
              let slot = HostedMenuBarReader.readBarLayout().slots.first(where: { $0.minX <= toggle.midX && toggle.midX < $0.maxX }),
              slot.width > ZoneItems.toggleLength else {
            return Self.fallbackItemPadding
        }
        return slot.width - ZoneItems.toggleLength
    }

    // MARK: - 间隔

    /// 让菜单栏正好显示这些间隔；新间隔出现在保存的位置。
    func syncGaps(_ gaps: [MenuBarGap]) {
        let wanted = Set(gaps.map(\.id))
        for (id, item) in gapItems where !wanted.contains(id) {
            items.remove(item)
            gapItems[id] = nil
        }
        for gap in gaps {
            let item = gapItems[gap.id] ?? makeGapItem(gap)
            item.length = gap.width
            item.button?.image = GapImage.image(for: gap)
        }
    }

    func frame(of gap: MenuBarGap) -> CGRect? {
        gapItems[gap.id]?.button.map { ZoneItems.cgRect(fromAppKit: $0.accessibilityFrame()) }
    }

    private func makeGapItem(_ gap: MenuBarGap) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: gap.width)
        item.autosaveName = gap.autosaveName
        // 点击时不高亮。
        (item.button?.cell as? NSButtonCell)?.highlightsBy = []
        gapItems[gap.id] = item
        return item
    }

    // MARK: - 在 MenuBarAgent 保存的位置里用的键

    var toggleKey: String? { agentKey(ofItem: ZoneItems.toggleAutosaveName) }

    /// 间隔器的键，即分区的边界。
    var anchors: MenuBarAgentLayout.ZoneAnchors? {
        agentKey(ofItem: ZoneItems.hiddenSpacerAutosaveName).map { hiddenKey in
            MenuBarAgentLayout.ZoneAnchors(
                hiddenSpacerKey: hiddenKey,
                alwaysHiddenSpacerKey: items.alwaysHiddenSpacer.flatMap { _ in agentKey(ofItem: ZoneItems.alwaysHiddenSpacerAutosaveName) }
            )
        }
    }

    /// 补位间隔器的键，按它跟随的分区间隔器的键查。
    var fillSpacerKeys: [String: String] {
        Dictionary(uniqueKeysWithValues: Self.fillSpacerAutosaveNames.compactMap { spacer, fill in
            agentKey(ofItem: spacer).flatMap { key in agentKey(ofItem: fill).map { (key, $0) } }
        })
    }

    func agentKey(of gap: MenuBarGap) -> String? { agentKey(ofItem: gap.autosaveName) }

    private func agentKey(ofItem autosaveName: String) -> String? {
        Bundle.main.bundleIdentifier.map { MenuBarAgentLayout.statusKey(bundleID: $0, autosaveName: autosaveName) }
    }
}
