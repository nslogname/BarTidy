import AppKit

/// macOS 14–26：收起时把间隔器拉到 5000pt，左边的图标就被推出屏幕。
@MainActor
final class WindowSpacerLayout: SpacerLayout {
    private let items: ZoneItems

    init(items: ZoneItems) {
        self.items = items
    }

    func prepare() {}

    func apply() {
        items.apply(
            to: items.hiddenSpacer, isExpanded: items.isHiddenExpanded,
            collapsedLength: ZoneItems.collapsedSpacerLength, showsDivider: items.showsZoneDividers
        )
        items.apply(
            to: items.alwaysHiddenSpacer, isExpanded: items.isAlwaysHiddenExpanded,
            collapsedLength: ZoneItems.collapsedSpacerLength, showsDivider: items.showsZoneDividers
        )
    }

    func releaseAll() {
        items.hiddenSpacer?.length = 0
        items.alwaysHiddenSpacer?.length = 0
    }

    /// 状态项的窗口比按钮每侧宽 7pt，占位要按窗口算。
    var toggleSlotFrame: CGRect? {
        items.toggleWindowFrame.map(ZoneItems.cgRect(fromAppKit:))
    }

    var leadingEdge: CGFloat? { items.leadingEdge }

    var hiddenSpacerWindowFrame: CGRect? { items.geometry().hiddenSpacerFrame }

    func openedSpacerWidth(includingAlwaysHidden: Bool) -> CGFloat {
        let padding = max(0, (items.toggleWindowFrame?.width ?? ZoneItems.toggleLength) - ZoneItems.toggleLength)
        return (ZoneItems.expandedSpacerLength + padding) * (includingAlwaysHidden ? 2 : 1)
    }
}
