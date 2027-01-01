import AppKit
import BarTidyCore

/// 一种菜单栏的全部实现。`AppState` 只认这个协议，不知道背后是哪个系统。
///
/// 两种系统的差别写成这里的一个方法，由两边各自实现。不设默认实现，也不提供「是不是 27」这样的标志，
/// 这样改一边时，编译器会提醒另一边。
@MainActor
protocol MenuBarBackend: AnyObject {
    var spacers: any SpacerLayout { get }
    var iconCapturer: any IconCapturing { get }
    var revealer: any IconRevealing { get }
    /// 读取图标此刻的位置，可在后台调用。
    var liveFrame: @Sendable (MenuBarItemSnapshot) -> CGRect? { get }
    /// 系统不支持在图标之间加间隔时为 nil。
    var gapEditor: (any GapEditing)? { get }
    /// 系统没有「系统与App保护覆盖」图标时为 nil。
    var protectionIndicator: (any ProtectionIndicatorControlling)? { get }

    /// 系统自己的图标是否不受「图标间距」影响。
    var spacingSkipsSystemIcons: Bool { get }

    // MARK: 生命周期与事件

    /// 状态项创建好之后调用一次。
    func start()
    /// 退出前停下后台任务，并撤掉还没用上的记录。
    func stop()
    func appsChanged(_ change: RunningAppsChange) async
    /// 定时检查，只在没有打扰用户时才动图标。
    func periodicCheck() async
    /// 有分区刚刚展开。
    func zonesOpened()
    /// 用户开始 ⌘ 拖动图标，此时分区还没有展开。
    /// - Parameter opensZones: 是否会为这次拖动展开分区。
    func dragBegan(opensZones: Bool)
    /// 图标已经落位、规则已经保存，`present` 是此刻的图标。
    func dropSaved(present: [MenuBarItemSnapshot])
    /// 一次拖动全部处理完。
    func dragEnded()

    // MARK: 读取

    func scan() -> [MenuBarItemSnapshot]
    /// 把同一分区的图标按菜单栏上从左到右的顺序排好。
    /// - Parameter settledKeys: 上一次没有图标被应用菜单盖住时的顺序。
    func leftToRight(_ items: [MenuBarItemSnapshot], settledKeys: [String]) -> [MenuBarItemSnapshot]
    /// 支持指定新图标位置时，在顺序里加上「新图标」标记。
    func addingMarker(to order: [MenuBarSection: [String]]) -> [MenuBarSection: [String]]
    /// 此刻的位置能否说明图标属于哪个分区。
    var tellsZonesReliably: Bool { get }
    /// 有应用图标的应用；扫描里的进程号过期时用它辨认。
    var iconApps: Set<String> { get }
    /// 是否还缺一次完整扫描：有的图标要先看到一次，之后才列得出来。
    var needsFullScan: Bool { get }

    /// 展开或收起之后调用，返回时间隔器的位置可信。
    func waitForSpacers(atLeast minimum: UInt64) async
    /// 所有分区展开之后调用，返回时每个图标都已画好，可以扫描和截图。
    func showAllForPreview() async
    func endPreview()
    /// Popup Bar 已经打开，更新其中的图标。不能阻塞主线程。
    /// - Parameter shown: Popup Bar 列出的图标。
    func refreshPopupIcons(_ shown: [MenuBarItemSnapshot]) async

    // MARK: 移动

    /// 请用户授权移动图标需要的文件夹。不需要授权时直接返回 true。
    func requestLayoutAccess() -> Bool
    /// 把草稿应用到菜单栏。规则已保存，辅助功能权限已确认。
    func applyDraft() async
    /// 执行归位计划，并更新图标列表。调用者持有 `isReconciling`。
    func carryOut(_ plan: ReconcilePlan, trigger: String, rescueOnly: Bool, capturesPreviews: Bool) async
    /// 能否只移出这一个图标。
    func canReveal(_ item: MenuBarItemSnapshot) -> Bool
    /// 分区正在展开，等图标停稳。
    /// - Returns: 应该点击的图标。
    func prepareClick(on item: MenuBarItemSnapshot) async -> MenuBarItemSnapshot
}

/// 在图标之间增删间隔。
@MainActor
protocol GapEditing: AnyObject {
    func addGap()
    func removeGap(_ gap: MenuBarGap)
    /// 让菜单栏里的间隔与设置一致。
    func sync()
}

/// 「系统与App保护覆盖」图标的显示方式。
@MainActor
protocol ProtectionIndicatorControlling: AnyObject {
    var style: ProtectionIndicatorStyle { get }
    /// 可能先请用户授权控制中心的设置文件夹。
    func change(to style: ProtectionIndicatorStyle) async
}

/// 一次应用启停。应用类型在收到通知时就要读，之后可能变。
struct RunningAppsChange {
    /// 新启动的应用，不含没有界面的。
    let launched: [String]
    /// 新启动的应用里只在菜单栏出现的。
    let launchedAgents: Set<NSRunningApplication>
    let quitApps: Set<NSRunningApplication>
    let quit: [String]

    init(old: Set<NSRunningApplication>, new: Set<NSRunningApplication>) {
        let added = new.subtracting(old)
        launched = added.filter { $0.activationPolicy != .prohibited }.compactMap(\.bundleIdentifier)
        launchedAgents = added.filter { $0.activationPolicy == .accessory }
        quitApps = old.subtracting(new)
        quit = quitApps.compactMap(\.bundleIdentifier)
    }
}
