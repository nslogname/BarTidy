import CoreGraphics

/// 间隔器怎样藏住图标。两种菜单栏各有一种实现。
@MainActor
protocol SpacerLayout: AnyObject {
    /// 创建状态项之前调用一次。
    func prepare()
    /// 让间隔器符合 `ZoneItems` 的展开状态。27 上分几步完成，返回时可能还没排好。
    func apply()
    /// 退出前放出所有图标。
    func releaseAll()

    /// ••• 在菜单栏里占的位置，含系统加的边距。
    var toggleSlotFrame: CGRect? { get }
    /// 图标最左能排到哪里，再往左系统就不画了。
    var leadingEdge: CGFloat? { get }
    /// 隐藏区间隔器的位置；不能用来判断剩余空间时为 nil。
    var hiddenSpacerWindowFrame: CGRect? { get }
    /// 分区展开后间隔器占的宽度。
    func openedSpacerWidth(includingAlwaysHidden: Bool) -> CGFloat
}
