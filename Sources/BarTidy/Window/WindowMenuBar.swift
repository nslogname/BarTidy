import AppKit
import BarTidyCore

/// macOS 14–26：每个图标是一个独立窗口，按窗口位置判断分区，移动靠 ⌘ 拖动。
@MainActor
final class WindowMenuBar: MenuBarBackend {
    /// 分区展开后，图标滑到位需要的时间。
    private static let previewDelay: UInt64 = 180_000_000
    private static let clickDelay: UInt64 = 150_000_000
    /// 没有变化时，最多连续跳过几次定时检查，约一分钟。
    private static let maxSkippedChecks = 9

    private unowned let context: any MenuBarContext
    private let zoneItems: ZoneItems
    private let itemList: WindowItemList
    private let writer: WindowLayoutWriter
    /// 上次定时检查时各图标窗口的位置。
    private var lastCheckedFrames: [CGWindowID: CGRect]?
    private var skippedChecks = 0

    let spacers: any SpacerLayout
    let iconCapturer: any IconCapturing = WindowIconCapturer()
    let revealer: any IconRevealing
    let liveFrame: @Sendable (MenuBarItemSnapshot) -> CGRect? = WindowMenuBarScanner.liveFrame
    let gapEditor: (any GapEditing)? = nil
    let protectionIndicator: (any ProtectionIndicatorControlling)? = nil

    let spacingSkipsSystemIcons = false

    init(context: any MenuBarContext, zoneItems: ZoneItems) {
        self.context = context
        self.zoneItems = zoneItems
        spacers = WindowSpacerLayout(items: zoneItems)
        itemList = WindowItemList(context: context, zoneItems: zoneItems)
        let mover = WindowZoneMover(zoneItems: zoneItems)
        revealer = WindowIconRevealer(zoneItems: zoneItems, mover: mover)
        writer = WindowLayoutWriter(context: context, zoneItems: zoneItems, itemList: itemList, mover: mover)
    }

    // MARK: - 生命周期与事件

    func start() {}

    func stop() {}

    /// 这些应用启动时没有系统通知，交给守护者检查。
    func appsChanged(_ change: RunningAppsChange) async {
        change.launchedAgents.filter { $0 != .current }.forEach(context.watchdog.appLaunched)
        change.quitApps.filter { $0.activationPolicy == .accessory }.forEach(context.watchdog.appTerminated)
    }

    /// 没有应用启停时，显示区的图标也可能滑进隐藏区，例如应用重建了图标。
    func periodicCheck() async {
        // 归位会展开分区并用光标拖动，用户正在用菜单栏时先等一等。
        guard context.permissions.accessibilityGranted, !context.isHiddenExpanded, !context.isAlwaysHiddenExpanded,
              !context.isPopupBarVisible, !context.isMenuBarDragActive, NSEvent.pressedMouseButtons == 0,
              !context.isCursorNearMenuBar, !context.isReconciling else {
            return
        }
        // 扫描比较慢，macOS 26 还要逐个询问应用，所以没有变化时跳过。
        let frames = CGSBridge.shared.menuBarWindowFrames()
        if let frames, frames == lastCheckedFrames, !context.reconciler.hasPendingWork, skippedChecks < Self.maxSkippedChecks {
            skippedChecks += 1
            return
        }
        guard !context.isStatusItemPopupOpen() else { return }
        skippedChecks = 0
        lastCheckedFrames = frames
        await context.reconcileAndRefresh(
            trigger: "定时检查", quietIfClean: true, forceCapturePreviews: false, rescueOnly: true, isPeriodic: true
        )
    }

    func zonesOpened() {}

    func dragBegan(opensZones: Bool) {}

    func dropSaved(present: [MenuBarItemSnapshot]) {}

    func dragEnded() {}

    // MARK: - 读取

    func scan() -> [MenuBarItemSnapshot] {
        itemList.scan()
    }

    func leftToRight(_ items: [MenuBarItemSnapshot], settledKeys: [String]) -> [MenuBarItemSnapshot] {
        LiveOrder.sorted(items, settledKeys: settledKeys)
    }

    func addingMarker(to order: [MenuBarSection: [String]]) -> [MenuBarSection: [String]] {
        order
    }

    var tellsZonesReliably: Bool { SectionClassifier.isGeometryConsistent(zoneItems.geometry()) }

    var iconApps: Set<String> { [] }

    var needsFullScan: Bool { false }

    func waitForSpacers(atLeast minimum: UInt64) async {
        await itemList.waitForSpacers(atLeast: minimum)
    }

    func showAllForPreview() async {
        await itemList.waitForSpacers(atLeast: Self.previewDelay)
    }

    func endPreview() {}

    func refreshPopupIcons(_ shown: [MenuBarItemSnapshot]) async {
        // macOS 26 不让截隐藏的图标，硬截还可能吞掉菜单栏的下一次点击。
        guard WindowMenuBarTraits.current.capturesHiddenIcons else { return }
        await context.captureIcons(of: shown)
    }

    // MARK: - 移动

    func requestLayoutAccess() -> Bool { true }

    func applyDraft() async {
        await writer.applyDraft()
    }

    func carryOut(_ plan: ReconcilePlan, trigger: String, rescueOnly: Bool, capturesPreviews: Bool) async {
        await writer.carryOut(plan, trigger: trigger, rescueOnly: rescueOnly, capturesPreviews: capturesPreviews)
    }

    func canReveal(_ item: MenuBarItemSnapshot) -> Bool { true }

    func prepareClick(on item: MenuBarItemSnapshot) async -> MenuBarItemSnapshot {
        await itemList.waitForSpacers(atLeast: Self.clickDelay)
        let items = itemList.scan()
        context.items = items
        // 先认窗口，同一应用开了多个实例时才不会点错。
        return items.first { $0.windowID == item.windowID } ?? items.first { $0.identity == item.identity } ?? item
    }
}
