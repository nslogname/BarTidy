import Foundation
import BarTidyCore

/// macOS 27：扫描图标。折叠进 « 的图标读不到，要先完整看过一次，之后才能补进列表。
@MainActor
final class HostedItemList {
    /// 分区展开后图标会滑动约 0.35 秒，其间上报的却是最终位置，截图要等它们停下。
    static let settleDelay: UInt64 = 450_000_000
    /// « 打开后排好图标需要的时间。
    private static let overflowDelay: UInt64 = 600_000_000

    private unowned let context: any MenuBarContext
    private let zoneItems: ZoneItems
    private let spacers: HostedSpacerLayout
    private let scanner = HostedMenuBarScanner()

    /// 启动后是否完整扫描过一次（分区全部展开、« 也打开过）。
    private(set) var hasSeenAll = false
    private var isOverflowOpenForPreview = false

    init(context: any MenuBarContext, zoneItems: ZoneItems, spacers: HostedSpacerLayout) {
        self.context = context
        self.zoneItems = zoneItems
        self.spacers = spacers
    }

    /// - Parameter entries: 已经在后台读好的图标；不传就现在读，会阻塞主线程。
    func scan(entries: [AccessibilityItems.Entry]? = nil) -> [MenuBarItemSnapshot] {
        let preferences = context.preferences
        let scanned = scanner.scan(
            entries: entries ?? HostedMenuBarReader.readVisibleEntries(excluding: getpid()),
            geometry: zoneItems.geometry(),
            language: preferences.language,
            anchors: spacers.anchors,
            gaps: preferences.gaps.compactMap { gap in
                spacers.agentKey(of: gap).map { .init(gap: gap, agentKey: $0, frame: spacers.frame(of: gap) ?? .zero) }
            }
        )
        // 保护指示图标移除之后，辅助功能仍然会列出它。
        return preferences.hidesProtectionIndicator
            ? scanned.filter { $0.identity.ownerKey != ProtectionIndicator.bundleID }
            : scanned
    }

    /// 在后台逐个读取应用的图标，不阻塞主线程。
    func rescan() async {
        let entries = await Self.readEntries()
        guard !context.isReconciling else { return }
        context.items = scan(entries: entries)
        context.syncDraftFromLive(force: false)
    }

    /// 上次扫描之后折叠的图标还带着旧位置，重新扫描才会标成不在屏幕上。只扫描不截图：折叠的图标截不到，
    /// 而且截过菜单栏之后，系统有时会丢掉紧接着的一次点击。
    func refreshBehindPopupBar() async {
        let entries = await Self.readEntries()
        // 期间分区展开了或图标移动了，读到的就已经过时。
        guard !Task.isCancelled, context.isPopupBarVisible, !context.isHiddenExpanded, !context.isReconciling else { return }
        context.items = scan(entries: entries)
    }

    /// 等展开的图标停稳，再打开 « 露出放不下的图标。
    func showAllForPreview() async {
        try? await Task.sleep(nanoseconds: Self.settleDelay)
        isOverflowOpenForPreview = HostedMenuBarReader.setOverflowExpanded(true)
        if isOverflowOpenForPreview {
            try? await Task.sleep(nanoseconds: Self.overflowDelay)
        }
        hasSeenAll = true
    }

    func endPreview() {
        guard isOverflowOpenForPreview else { return }
        isOverflowOpenForPreview = false
        HostedMenuBarReader.setOverflowExpanded(false)
    }

    private static func readEntries() async -> [AccessibilityItems.Entry] {
        let ownPID = getpid()
        return await Task.detached(priority: .userInitiated) {
            HostedMenuBarReader.readVisibleEntries(excluding: ownPID)
        }.value
    }
}
