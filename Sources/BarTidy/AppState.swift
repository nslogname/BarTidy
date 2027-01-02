import Foundation
import AppKit
import SwiftUI
import ServiceManagement
import BarTidyCore

@MainActor
public final class AppState: ObservableObject, MenuBarContext {
    @Published public var preferences: BarTidyPreferences {
        didSet {
            guard !isLoadingPreferences else { return }
            preferencesStore.save(preferences)
            statusBar.configureAlwaysHiddenSpacer(enabled: preferences.alwaysHiddenEnabled)
            statusBar.updateHoverTracking(enabled: preferences.hoverToExpand)
            statusBar.setZoneDividers(shown: preferences.showsZoneDividers)
            if oldValue.gaps != preferences.gaps {
                backend.gapEditor?.sync()
            }
            if oldValue.language != preferences.language {
                statusBar.updateTooltip(language: preferences.language)
                onLanguageChanged?(preferences.language)
                refreshItemsOnly()
            }
            if oldValue.newItemsSection != preferences.newItemsSection {
                syncDraftFromLive(force: false)
            }
        }
    }

    @Published public var items: [MenuBarItemSnapshot] = [] {
        didSet {
            guard !items.contains(where: \.isCoveredByMenus) else { return }
            settledKeys = LiveOrder.sorted(items, settledKeys: []).map(\.id)
        }
    }
    /// Left-to-right order of the icons in the last scan without icons covered by app menus.
    var settledKeys: [String] = []
    @Published public var itemIcons: [String: CapturedMenuItemIcon] = [:]
    @Published public var permissions: PermissionManager.Status = PermissionManager.currentStatus()
    @Published public internal(set) var isShowingPermissionGuide = false
    @Published public var isHiddenExpanded: Bool = false
    @Published public var isAlwaysHiddenExpanded: Bool = false
    @Published public var isPopupBarVisible: Bool = false {
        didSet { statusBar.setPopupBarShown(isPopupBarVisible) }
    }
    /// Whether the Popup Bar lists the Always Hidden icons too, after an Option-click on the toggle.
    @Published public internal(set) var popupShowsAlwaysHidden = false
    @Published public var isReconciling: Bool = false
    @Published public var applyProgressText: String? = nil
    @Published public var draftOrder: [MenuBarSection: [String]] = [.shown: [], .hidden: [], .alwaysHidden: []]
    @Published public var hasPendingDraftChanges: Bool = false
    @Published public var launchAtLogin: Bool = false
    @Published public var diagnosticLogs: [DiagnosticEvent] = []
    @Published public var updateState: UpdateUIState = .idle
    @Published public var copiedBrewCommand: Bool = false
    @Published public var menuBarSpacing: MenuBarSpacingOverrides = MenuBarSpacing.currentOverrides()
    /// True after a successful restore in this session; the change only fully applies after logging out and back in.
    /// Set after a spacing change until the owning apps are relaunched.
    @Published public var menuBarSpacingPendingRelaunch: Bool = false

    @Published public var isRelaunchingMenuBarApps: Bool = false

    @Published public var menuBarAppRelaunchFailures: [String] = []

    public enum UpdateUIState: Equatable {
        case idle
        case checking
        case upToDate(current: String)
        case available(ReleaseInfo)
        case error(String)
    }

    public var currentVersionString: String {
        UpdateChecker.currentAppVersion
    }

    public var releasesPageURL: URL {
        updateChecker.releasesPageURL
    }

    private let zoneItems = ZoneItems()
    /// 当前系统的菜单栏实现。只创建这一个，另一个系统的代码不会运行，也不占内存。
    lazy var backend: any MenuBarBackend = switch MenuBarSystem.current {
    case .window: WindowMenuBar(context: self, zoneItems: zoneItems)
    case .hosted: HostedMenuBar(context: self, zoneItems: zoneItems)
    }
    private(set) lazy var statusBar = StatusBarController(items: zoneItems, layout: backend.spacers)
    public let watchdog = WatchdogCoordinator()
    public var onLanguageChanged: ((AppLanguage) -> Void)?

    public func t(_ key: L10nKey) -> String {
        L10n.text(key, lang: preferences.language)
    }

    public func tf(_ key: L10nKey, _ args: CVarArg...) -> String {
        String(format: L10n.text(key, lang: preferences.language), arguments: args)
    }

    /// Height (pt) below a display's top edge where the cursor still counts as "on the menu bar" for auto-collapse.
    private static let menuBarHoverBand: CGFloat = 48

    private let preferencesStore = PreferencesStore()
    let reconciler = ReconcilerEngine()

    /// Reports `LSUIElement` apps too, unlike NSWorkspace's launch notification.
    private var runningAppsObservation: NSKeyValueObservation?

    let clickForwarder = ClickForwarder()
    lazy var captureEngine = IconCaptureEngine(capturer: backend.iconCapturer)
    let updateChecker = UpdateChecker()
    public let updateInstaller = UpdateInstaller()
    let updateWindowController = UpdateWindowController()
    /// 最近一次检查到的新版本，再次检查期间也保留。
    @Published public internal(set) var newRelease: ReleaseInfo?
    /// 启动后第一次定时检查就查一次更新。
    var nextUpdateCheck: Date = .distantPast
    var updateCard: UpdateCardPanel?

    private var isLoadingPreferences = false

    /// The user chose "Later"; the guide stays away until BarTidy starts again.
    var hasPostponedPermissionGuide = false

    var autoCollapseTask: Task<Void, Never>?
    var popupRefreshTask: Task<Void, Never>?

    private let dragMonitor = MenuBarDragMonitor()

    let toggleHotKey = GlobalHotKey()

    /// The combination last chosen in Settings is taken by macOS, so the previous one stays.
    @Published public internal(set) var isToggleShortcutRejected = false

    var isMenuBarDragActive = false

    /// Zones open before a ⌘-drag revealed them all; nil once the user or auto-collapse changed them again.
    var expansionBeforeDrag: (hidden: Bool, alwaysHidden: Bool)?

    var dragSettleTask: Task<Void, Never>?

    /// Time the bar needs to lay out a dropped icon.
    static let dragSettleDelay: UInt64 = 400_000_000

    static let collapseDelayAfterDrag: Double = 1.5

    /// Windows on screen when the zones last expanded; only popups opened since then hold back auto-collapse.
    private var windowsBeforeExpansion: Set<CGWindowID> = []

    @Published public internal(set) var protectionIndicatorStyle: ProtectionIndicatorStyle = .icon

    @Published public internal(set) var isChangingProtectionIndicator = false

    var returnIconTask: Task<Void, Never>?

    /// Runs while the last icon goes back. A click meanwhile waits for it instead of being ignored.
    var putBackTask: Task<Void, Never>?

    /// How long a clicked Popup Bar icon or its zone stays in the menu bar, if its menu is closed by then.
    static let collapseDelayAfterPopupClick: Double = 5

    /// How often to check whether the menu of a clicked icon has closed.
    static let popupPollInterval: Duration = .milliseconds(500)

    var popupPanel: PopupBarPanel?
    private var lastToggleDate: Date = .distantPast

    public init() {
        self.isLoadingPreferences = true
        self.preferences = preferencesStore.load()
        self.isLoadingPreferences = false
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    public func bootstrap(onOpenSettings: @escaping () -> Void) {
        statusBar.setup(
            alwaysHiddenEnabled: preferences.alwaysHiddenEnabled,
            hoverEnabled: preferences.hoverToExpand,
            showsZoneDividers: preferences.showsZoneDividers,
            language: preferences.language
        )
        backend.start()

        statusBar.onToggleClick = { [weak self] includeAlwaysHidden in
            Task { @MainActor [weak self] in
                await self?.handleToggleAction(includeAlwaysHidden: includeAlwaysHidden)
            }
        }

        statusBar.onHoverEnter = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isHiddenExpanded, !self.isPopupBarVisible else { return }
                await self.handleToggleAction(includeAlwaysHidden: false)
            }
        }

        statusBar.onRightClickMenu = { [weak self] button in
            self?.presentContextMenu(from: button, onOpenSettings: onOpenSettings)
        }

        watchdog.onAppLaunched = { [weak self] ownerKey, displayName in
            guard let self else { return }
            self.reconciler.handleAppLaunched(ownerKey: ownerKey)
            self.log(.info, "检测到应用启动：\(displayName)（已重置重试计数）")
        }

        watchdog.onAppTerminated = { [weak self] ownerKey, displayName in
            guard let self else { return }
            self.reconciler.handleAppTerminated(ownerKey: ownerKey)
            self.log(.info, "检测到应用退出：\(displayName)（已清理旧窗口记录）")
            self.refreshItemsOnly()
        }

        watchdog.onEnvironmentChanged = { [weak self] reason in
            Task { @MainActor [weak self] in
                await self?.reconcileAndRefresh(trigger: reason, quietIfClean: true, rescueOnly: true)
            }
        }

        watchdog.onPeriodicTick = { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshPermissions()
                await self?.backend.periodicCheck()
                self?.remindOfUpdates()
            }
        }

        watchdog.start()
        observeRunningApps()
        dragMonitor.onBegan = { [weak self] in self?.menuBarDragBegan() }
        dragMonitor.onEnded = { [weak self] in self?.menuBarDragEnded() }
        dragMonitor.start()
        toggleHotKey.onPress = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.handleToggleAction(includeAlwaysHidden: false)
            }
        }
        resumeToggleShortcut()

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            await self.reconcileAndRefresh(trigger: "启动对齐", quietIfClean: true, forceCapturePreviews: true, rescueOnly: false)
        }
    }

    public func shutdown() {
        autoCollapseTask?.cancel()
        dragSettleTask?.cancel()
        dragMonitor.stop()
        runningAppsObservation = nil
        backend.stop()
        watchdog.stop()
        popupPanel?.hidePanel()
        returnIconTask?.cancel()
        backend.revealer.putBackBeforeQuitting()
        updateWindowController.close()
        updateCard?.close()
        statusBar.resetAllSpacersForTermination()
    }

    public func refreshPermissions() {
        // 赋值就会刷新界面，而定时检查每次都会走到这里。
        let current = PermissionManager.currentStatus()
        if current != permissions {
            permissions = current
        }
    }

    // MARK: - Rock-Solid Expand / Collapse & Zero-Flicker Popup Bar

    public func handleToggleAction(includeAlwaysHidden: Bool) async {
        // Reconcile / apply / preview refresh restore their own saved expansion state when they finish,
        // which would silently undo a toggle made mid-operation.
        hideUpdateCard()
        await putBackTask?.value
        guard !isReconciling else { return }
        let now = Date()
        guard now.timeIntervalSince(lastToggleDate) >= 0.12 else { return }
        lastToggleDate = now
        await returnRevealedIcon()

        let includesAlwaysHidden = includeAlwaysHidden && preferences.alwaysHiddenEnabled
        if !usesPopupBar(includingAlwaysHidden: includesAlwaysHidden) {
            if isPopupBarVisible {
                hidePopupBar()
            }

            if includesAlwaysHidden {
                let targetState = !isAlwaysHiddenExpanded
                setExpansionState(hidden: targetState, alwaysHidden: targetState)
            } else {
                let targetState = !isHiddenExpanded
                setExpansionState(hidden: targetState, alwaysHidden: false)
            }

            if isHiddenExpanded || isAlwaysHiddenExpanded {
                scheduleAutoCollapseIfNeeded()
            } else {
                autoCollapseTask?.cancel()
            }
            return
        }

        if isPopupBarVisible, popupShowsAlwaysHidden || !includesAlwaysHidden {
            hidePopupBar()
        } else if isHiddenExpanded {
            // Opened for a click in the Popup Bar; one more click closes the zones like in inline mode.
            collapseAll()
        } else {
            showPopupBarInstant(includingAlwaysHidden: includesAlwaysHidden)
        }
    }

    /// Whether a click on the toggle is about the Popup Bar rather than the zone in the menu bar.
    private func usesPopupBar(includingAlwaysHidden: Bool) -> Bool {
        switch preferences.expandMode {
        case .inline: return false
        case .popupBar: return true
        case .automatic:
            if isPopupBarVisible || isHiddenExpanded { return isPopupBarVisible }
            guard let edge = backend.spacers.leadingEdge else { return false }
            return !ShownZoneRoom.hiddenZoneFits(
                items: items,
                toggleFrame: backend.spacers.toggleSlotFrame,
                hiddenSpacerFrame: backend.spacers.hiddenSpacerWindowFrame,
                spacerWidth: backend.spacers.openedSpacerWidth(includingAlwaysHidden: includingAlwaysHidden),
                leadingEdge: edge,
                zones: includingAlwaysHidden ? [.hidden, .alwaysHidden] : [.hidden]
            )
        }
    }

    public func collapseAll() {
        autoCollapseTask?.cancel()
        hidePopupBar()
        setExpansionState(hidden: false, alwaysHidden: false)
    }

    /// Whether moving an icon now would not get in the way of the user.
    var isMenuBarIdle: Bool {
        // With a context menu of the Layout Manager open, updating the tiles would void the choice made in it.
        NSEvent.pressedMouseButtons == 0 && !isCursorNearMenuBar && RunLoop.main.currentMode != .eventTracking
            && !isStatusItemPopupOpen()
    }

    private func observeRunningApps() {
        runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.new, .old]) { [weak self] _, change in
            let change = RunningAppsChange(old: Set(change.oldValue ?? []), new: Set(change.newValue ?? []))
            Task { @MainActor [weak self] in
                await self?.backend.appsChanged(change)
            }
        }
    }

    func setExpansionState(hidden: Bool, alwaysHidden: Bool) {
        expansionBeforeDrag = nil
        if hidden || alwaysHidden {
            rememberWindowsBeforeExpansion()
        }
        statusBar.setExpanded(hidden: hidden, alwaysHidden: alwaysHidden)
        syncExpansionPublishedState()
        if hidden || alwaysHidden {
            backend.zonesOpened()
        }
    }

    func syncExpansionPublishedState() {
        isHiddenExpanded = statusBar.isHiddenExpanded
        isAlwaysHiddenExpanded = statusBar.isAlwaysHiddenExpanded
    }

    func scheduleAutoCollapseIfNeeded(customDelay: Double? = nil) {
        autoCollapseTask?.cancel()
        let seconds = customDelay ?? preferences.autoCollapseSeconds
        guard seconds > 0, (isHiddenExpanded || isAlwaysHiddenExpanded) else { return }

        autoCollapseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            while !Task.isCancelled {
                guard let self, (self.isHiddenExpanded || self.isAlwaysHiddenExpanded) else { return }
                // Collapsing takes the icon away, which closes the menu or popover the user is still looking at.
                let isInUse = { self.isCursorNearMenuBar || self.isStatusItemPopupOpen() }
                if !isInUse() {
                    await self.recaptureVisibleIcons { $0.currentSection != .shown }
                    guard !Task.isCancelled else { return }
                }
                if isInUse() {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    continue
                }
                self.setExpansionState(hidden: false, alwaysHidden: false)
                return
            }
        }
    }

    func rememberWindowsBeforeExpansion() {
        // Going from Hidden to Always Hidden must not write off a popup that is already open.
        guard !isHiddenExpanded, !isAlwaysHiddenExpanded else { return }
        windowsBeforeExpansion = Set(StatusItemPopups.onscreenWindows().map(\.windowNumber))
    }

    func isStatusItemPopupOpen() -> Bool {
        let displays = NSScreen.screens
            .compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
            .map(CGDisplayBounds)
        let popups = StatusItemPopups.popups(
            in: StatusItemPopups.onscreenWindows(), displays: displays, ignoring: windowsBeforeExpansion
        )
        return !statusItemOwners(among: Set(popups.map(\.pid))).isEmpty
    }

    /// Picks the apps that own a status item. BarTidy itself is left out.
    /// - Parameter pids: Apps to check.
    func statusItemOwners(among pids: Set<pid_t>) -> Set<pid_t> {
        // By bundle ID as well: `items` keeps the old PID of an app that relaunched while its icon is folded.
        let iconApps = backend.iconApps
        let itemPIDs = Set(items.map(\.pid))
        return pids.filter { pid in
            pid != getpid() && (itemPIDs.contains(pid)
                || NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.map(iconApps.contains) == true)
        }
    }

    /// True when the cursor is within the top band of whichever display it is on (any display can host a menu bar).
    var isCursorNearMenuBar: Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else {
            return false
        }
        return mouse.y >= screen.frame.maxY - Self.menuBarHoverBand
    }

    public func log(_ level: DiagnosticEvent.Level, _ message: String) {
        diagnosticLogs.insert(DiagnosticEvent(level: level, message: message), at: 0)
        if diagnosticLogs.count > 80 {
            diagnosticLogs.removeLast(diagnosticLogs.count - 80)
        }
    }
}
