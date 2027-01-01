import AppKit
import BarTidyCore

/// macOS 27：所有图标由 MenuBarAgent 画在一个窗口里，分区和顺序取决于它保存的位置，放不下的图标折叠进 «。
@MainActor
final class HostedMenuBar: MenuBarBackend {
    /// 从 Popup Bar 点击的图标，在分区展开时多久找一次、最多找几次。
    private nonisolated static let clickPollInterval: UInt64 = 40_000_000
    private nonisolated static let clickPollCount = 25
    /// 没有变化时，最多连续跳过几次定时检查，约一分钟。
    private static let maxSkippedChecks = 9

    private unowned let context: any MenuBarContext
    private let hostedSpacers: HostedSpacerLayout
    private let itemList: HostedItemList
    private let positions: AgentPositions
    private let writer: HostedLayoutWriter
    private let newItems: NewItemPlacer
    private let gaps: HostedGapEditor
    private let tooltipSweep: TooltipSweep
    private let indicator: ProtectionIndicatorControl?
    /// 上次定时检查时的情况；为 nil 时下次一定检查。
    private var lastChecked: CheckedState?
    private var skippedChecks = 0

    private struct CheckedState: Equatable {
        let positions = MenuBarAgentLayout.savedPositions()
        let screens = NSScreen.screens.map(\.frame)
    }

    let iconCapturer: any IconCapturing = HostedIconCapturer()
    let revealer: any IconRevealing
    let liveFrame: @Sendable (MenuBarItemSnapshot) -> CGRect? = HostedMenuBarScanner.liveFrame
    var spacers: any SpacerLayout { hostedSpacers }
    var gapEditor: (any GapEditing)? { gaps }
    var protectionIndicator: (any ProtectionIndicatorControlling)? { indicator }

    let spacingSkipsSystemIcons = true

    init(context: any MenuBarContext, zoneItems: ZoneItems) {
        self.context = context
        let spacers = HostedSpacerLayout(items: zoneItems)
        hostedSpacers = spacers
        itemList = HostedItemList(context: context, zoneItems: zoneItems, spacers: spacers)
        positions = AgentPositions(context: context, spacers: spacers, itemList: itemList)
        let restarter = AgentRestarter(context: context)
        writer = HostedLayoutWriter(context: context, spacers: spacers, itemList: itemList, positions: positions, restarter: restarter)
        newItems = NewItemPlacer(context: context, spacers: spacers, itemList: itemList, positions: positions, restarter: restarter)
        gaps = HostedGapEditor(context: context, spacers: spacers, positions: positions)
        revealer = HostedIconRevealer(spacers: spacers, positions: positions)
        tooltipSweep = TooltipSweep(context: context)
        indicator = ProtectionIndicator.isSupported ? ProtectionIndicatorControl(context: context) : nil
    }

    // MARK: - 生命周期与事件

    func start() {
        hostedSpacers.syncGaps(context.preferences.gaps)
        // 创建状态项时间隔器也会变化，那时还不该改位置，所以在这之后才接上。
        hostedSpacers.onFillSpacerWillAppear = { [weak self] spacerKey in
            self?.positions.saveFillSpacer(besideSpacer: spacerKey) ?? false
        }
        hostedSpacers.onHiddenSpacerWillReturn = { [weak self] in
            self?.positions.undoSpacerDrift()
        }
        tooltipSweep.start()
        indicator?.start()
    }

    func stop() {
        gaps.stop()
        tooltipSweep.stop()
        indicator?.stop()
        newItems.releaseAll()
    }

    /// 先撤掉退出的应用的预留，再为新启动的预留，最后才扫描。
    func appsChanged(_ change: RunningAppsChange) async {
        lastChecked = nil
        newItems.release(ofApps: change.quit)
        for bundleID in change.launched where bundleID != Bundle.main.bundleIdentifier {
            await newItems.reserve(for: bundleID)
        }
        await itemList.rescan()
    }

    /// 完整检查要逐个查询应用，比较慢，所以没有变化时跳过。
    func periodicCheck() async {
        let state = CheckedState()
        if state == lastChecked, skippedChecks < Self.maxSkippedChecks {
            skippedChecks += 1
            return
        }
        skippedChecks = 0
        // 等待期间应用列表变化时会清掉它，所以先记下。
        lastChecked = state
        AgentKeyAliases.setOutdated()
        if await !newItems.placeIfNeeded() {
            lastChecked = nil
        }
        // 可能接上或拔掉了显示器。
        hostedSpacers.syncFillSpacers()
    }

    /// « 这时出现。空闲时检查得慢，可能错过光标一碰就收起的情况，所以马上重新开始。
    func zonesOpened() {
        tooltipSweep.start()
    }

    func dragBegan(opensZones: Bool) {
        positions.undoSpacerDrift()
        if opensZones {
            positions.rememberBeforeDrag()
        }
    }

    func dropSaved(present: [MenuBarItemSnapshot]) {
        positions.restoreAfterDrop(present: present)
    }

    func dragEnded() {
        positions.forgetDrag()
    }

    // MARK: - 读取

    func scan() -> [MenuBarItemSnapshot] {
        itemList.scan()
    }

    /// 扫描结果已按保存的位置从右到左排好。折叠的图标只有旧位置，不能按位置排序。
    func leftToRight(_ items: [MenuBarItemSnapshot], settledKeys: [String]) -> [MenuBarItemSnapshot] {
        items.reversed()
    }

    func addingMarker(to order: [MenuBarSection: [String]]) -> [MenuBarSection: [String]] {
        let section = context.preferences.newItemsSection
        var order = order
        order[section] = NewItemPlacement.insertingMarker(
            into: order[section] ?? [], saved: context.preferences.sectionOrder[section.rawValue] ?? [], section: section
        )
        return order
    }

    /// 分区看保存的位置，菜单栏再满也准；那时连间隔器自己都会折叠。
    var tellsZonesReliably: Bool { true }

    var iconApps: Set<String> {
        Set((context.preferences.knownMenuBarAgentKeys ?? []).compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:)))
    }

    var needsFullScan: Bool { !itemList.hasSeenAll }

    /// 分区不看间隔器的位置，等够时间就行。
    func waitForSpacers(atLeast minimum: UInt64) async {
        try? await Task.sleep(nanoseconds: minimum)
    }

    func showAllForPreview() async {
        await itemList.showAllForPreview()
    }

    func endPreview() {
        itemList.endPreview()
    }

    func refreshPopupIcons(_ shown: [MenuBarItemSnapshot]) async {
        await itemList.refreshBehindPopupBar()
    }

    // MARK: - 移动

    func requestLayoutAccess() -> Bool {
        FolderAccess.request(
            MenuBarAgentLayout.settingsFolder, message: context.t(.permLayoutPanelMessage), prompt: context.t(.protectionAccessAllow)
        )
    }

    func applyDraft() async {
        if !context.permissions.layoutAccessGranted, requestLayoutAccess() {
            context.refreshPermissions()
        }
        guard context.permissions.layoutAccessGranted else {
            context.log(.warning, "布局规则已保存，但没有菜单栏布局的访问权限，无法移动图标")
            return
        }
        await writer.applyDraft()
    }

    func carryOut(_ plan: ReconcilePlan, trigger: String, rescueOnly: Bool, capturesPreviews: Bool) async {
        await writer.carryOut(plan, trigger: trigger, capturesPreviews: capturesPreviews)
    }

    /// 同一应用有几个没有名称的图标时，只能靠顺序区分，单独移出一个就认不出来了。
    func canReveal(_ item: MenuBarItemSnapshot) -> Bool {
        item.identity.hintTitle != nil
            || !context.items.contains { $0.id != item.id && $0.identity.ownerKey == item.identity.ownerKey }
    }

    /// 等图标停在菜单栏里。放不下的图标仍折叠在 « 里，要替它打开 «；分区收起时系统会自己关上。
    func prepareClick(on item: MenuBarItemSnapshot) async -> MenuBarItemSnapshot {
        await Task.detached(priority: .userInitiated) {
            var previous: CGRect?
            for _ in 0..<Self.clickPollCount {
                try? await Task.sleep(nanoseconds: Self.clickPollInterval)
                let frame = HostedMenuBarScanner.liveFrame(of: item)
                if let frame, frame == previous {
                    return
                }
                if frame == nil {
                    HostedMenuBarReader.setOverflowExpanded(true)
                }
                previous = frame
            }
        }.value
        // 折叠后编号不变，不用为它重新扫描所有应用。
        return item
    }
}
