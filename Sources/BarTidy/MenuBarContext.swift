import Foundation
import BarTidyCore

/// 菜单栏实现能向 `AppState` 读写的内容，仅限这些。
@MainActor
protocol MenuBarContext: AnyObject {
    var statusBar: StatusBarController { get }
    var watchdog: WatchdogCoordinator { get }
    var reconciler: ReconcilerEngine { get }

    var preferences: BarTidyPreferences { get set }
    var permissions: PermissionManager.Status { get }
    var items: [MenuBarItemSnapshot] { get set }
    var draftOrder: [MenuBarSection: [String]] { get }
    var hasPendingDraftChanges: Bool { get set }
    /// 正在移动图标。为 true 时不响应切换，也不开始别的移动；设置者负责在每条返回路径上复位。
    var isReconciling: Bool { get set }
    var applyProgressText: String? { get set }

    var isHiddenExpanded: Bool { get }
    var isAlwaysHiddenExpanded: Bool { get }
    var isPopupBarVisible: Bool { get }
    var isMenuBarDragActive: Bool { get }
    var isCursorNearMenuBar: Bool { get }
    func isStatusItemPopupOpen() -> Bool
    /// 从这些进程里挑出有状态栏图标的。
    func statusItemOwners(among pids: Set<pid_t>) -> Set<pid_t>

    func refreshPermissions()
    func refreshItemsOnly()
    /// 直接用 `statusBar` 展开或收起之后，把状态同步给界面。
    func syncExpansionPublishedState()
    func liveSectionOrderMap() -> [MenuBarSection: [String]]
    func syncDraftFromLive(force: Bool)
    func moveDraftItem(key: String, toSection destination: MenuBarSection, beforeKey: String?)
    func captureIcons(of items: [MenuBarItemSnapshot]) async
    /// 调用者持有 `isReconciling`。
    func performPreviewRefresh() async
    func reconcileAndRefresh(trigger: String, quietIfClean: Bool, forceCapturePreviews: Bool, rescueOnly: Bool, isPeriodic: Bool) async

    func log(_ level: DiagnosticEvent.Level, _ message: String)
    func t(_ key: L10nKey) -> String
    func tf(_ key: L10nKey, _ args: CVarArg...) -> String
}
