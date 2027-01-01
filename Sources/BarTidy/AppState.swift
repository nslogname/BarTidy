import Foundation
import AppKit
import SwiftUI
import ServiceManagement
import BarTidyCore

@MainActor
public final class AppState: ObservableObject {
    @Published public var preferences: BarTidyPreferences {
        didSet {
            guard !isLoadingPreferences else { return }
            preferencesStore.save(preferences)
            statusBar.configureAlwaysHiddenSpacer(enabled: preferences.alwaysHiddenEnabled)
            statusBar.updateHoverTracking(enabled: preferences.hoverToExpand)
            statusBar.setZoneDividers(shown: preferences.showsZoneDividers)
            if oldValue.gaps != preferences.gaps {
                hostedSpacers?.syncGaps(preferences.gaps)
                refreshOnceGapsSettle()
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
    private var settledKeys: [String] = []
    @Published public var itemIcons: [String: CapturedMenuItemIcon] = [:]
    @Published public var permissions: PermissionManager.Status = PermissionManager.currentStatus()
    @Published public private(set) var isShowingPermissionGuide = false
    @Published public var isHiddenExpanded: Bool = false
    @Published public var isAlwaysHiddenExpanded: Bool = false
    @Published public var isPopupBarVisible: Bool = false {
        didSet { statusBar.setPopupBarShown(isPopupBarVisible) }
    }
    /// Whether the Popup Bar lists the Always Hidden icons too, after an Option-click on the toggle.
    @Published public private(set) var popupShowsAlwaysHidden = false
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

    let statusBar: StatusBarController
    private let zoneItems: ZoneItems
    private let spacers: any SpacerLayout
    private let hostedSpacers: HostedSpacerLayout?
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

    /// Distance (pt) from the menu bar to the first item of the right-click menu. AppKit draws 5pt of menu above that
    /// item, and a menu that touches the bar has its first item folded away.
    private static let contextMenuGap: CGFloat = 6

    private var isHostedMenuBar: Bool { MenuBarSystem.current == .hosted }
    private let preferencesStore = PreferencesStore()
    private let windowScanner = WindowMenuBarScanner()
    private let hostedScanner = HostedMenuBarScanner()
    private let reconciler = ReconcilerEngine()

    /// macOS 27+: whether one full scan (zones expanded, « opened) has listed every item since launch.
    private var hasPeekedOverflow = false
    /// How often, and how many times, a clicked Popup Bar icon is looked up while its zone opens.
    private nonisolated static let revealPollInterval: UInt64 = 40_000_000
    private nonisolated static let revealPollCount = 25
    private static let spacerPollInterval: UInt64 = 20_000_000
    private static let spacerPollCount = 25
    /// How many checks in a row must find every icon in the same place before the next one is moved.
    private static let stillCheckCount = 4

    private var lastMenuBarAgentRestart: Date?

    /// Time for the « overflow to lay out its items after opening.
    private static let overflowPeekDelay: UInt64 = 600_000_000

    /// Time for MenuBarAgent to re-lay out the bar after its saved positions change.
    private static let menuBarAgentSettleDelay: UInt64 = 450_000_000

    /// How often applying a layout may correct a wrongly assumed key before it gives up.
    private static let maxApplyAttempts = 4

    /// Minimum time between two MenuBarAgent restarts, so a burst of reconciles cannot make the bar flicker.
    private static let menuBarAgentRestartCooldown: TimeInterval = 8

    /// Saved positions before any icon that is new now was registered; see `NewItemPlacement.undoingDrift`.
    private var positionsBeforeNewItems: [String: Int]?

    /// Positions saved for running apps whose icon has not shown up yet; see `reserveMarkerPosition`.
    private var reservedItemKeys: Set<String> = []

    /// Reports `LSUIElement` apps too, unlike NSWorkspace's launch notification.
    private var runningAppsObservation: NSKeyValueObservation?

    /// Time an app gets after launch to create its status item.
    private static let newItemCreationDelay: TimeInterval = 3

    /// How long the Hidden zone opens so MenuBarAgent registers a new icon, then the time it needs afterwards.
    private static let newItemRevealDelay: UInt64 = 1_500_000_000

    private static let newItemRegistrationDelay: UInt64 = 2_000_000_000

    /// How long a launched app's reservation waits for a running reconcile, and how often it checks.
    private static let reservationTimeout: TimeInterval = 10

    private static let reservationRetryDelay: UInt64 = 100_000_000

    /// Time MenuBarAgent needs to move icons after a position rewrite when no restart is required.
    private static let liveMoveDelay: UInt64 = 1_200_000_000

    private let mover = IconMover()
    private let clickForwarder = ClickForwarder()
    private let captureEngine = IconCaptureEngine(capturer: MenuBarSystem.current == .hosted ? HostedIconCapturer() : WindowIconCapturer())
    private let updateChecker = UpdateChecker()
    public let updateInstaller = UpdateInstaller()
    private let updateWindowController = UpdateWindowController()

    private var isLoadingPreferences = false

    /// The user chose "Later"; the guide stays away until BarTidy starts again.
    private var hasPostponedPermissionGuide = false

    private var autoCollapseTask: Task<Void, Never>?
    private var popupRefreshTask: Task<Void, Never>?

    private let dragMonitor = MenuBarDragMonitor()

    private let toggleHotKey = GlobalHotKey()

    /// The combination last chosen in Settings is taken by macOS, so the previous one stays.
    @Published public private(set) var isToggleShortcutRejected = false

    private var isMenuBarDragActive = false

    /// Zones open before a ⌘-drag revealed them all; nil once the user or auto-collapse changed them again.
    private var expansionBeforeDrag: (hidden: Bool, alwaysHidden: Bool)?

    /// MenuBarAgent's saved positions before the drag; see `ManualMoves.drifted`.
    private var positionsBeforeDrag: [String: Int]?

    private var dragSettleTask: Task<Void, Never>?

    private var gapSettleTask: Task<Void, Never>?

    /// macOS places a new or resized gap a moment later; until then its frame is not its real one.
    private static let gapSettleDelay: Duration = .milliseconds(500)

    /// Time the bar needs to lay out a dropped icon.
    private static let dragSettleDelay: UInt64 = 400_000_000

    private static let collapseDelayAfterDrag: Double = 1.5

    /// Windows on screen when the zones last expanded; only popups opened since then hold back auto-collapse.
    private var windowsBeforeExpansion: Set<CGWindowID> = []

    private var strayTooltipTask: Task<Void, Never>?

    @Published public private(set) var protectionIndicatorStyle: ProtectionIndicatorStyle = .icon

    @Published public private(set) var isChangingProtectionIndicator = false

    private var protectionIndicatorTask: Task<Void, Never>?

    private static let protectionIndicatorInterval: UInt64 = 2_000_000_000

    /// Removals in a row after which an icon that is still there counts as a failure.
    private static let protectionIndicatorMaxAttempts = 3

    /// Pause after a failure, so a macOS update that breaks this is not answered with constant writes.
    private static let protectionIndicatorRetryDelay: UInt64 = 60_000_000_000

    /// When each stray tooltip still on screen was last clicked away, so a fading one is not clicked again.
    private var strayTooltipDismissals: [CGWindowID: Date] = [:]

    /// Misrouted tooltips open about 1s after the cursor stops on «, so sweep often while it is near the bar.
    private static let strayTooltipFastInterval: UInt64 = 150_000_000

    private static let strayTooltipIdleInterval: UInt64 = 2_000_000_000

    /// Keep sweeping often this long after the cursor left the bar: the tooltip opens later, wherever the cursor is.
    private static let strayTooltipFollowUp: TimeInterval = 4

    /// Icons under « and the cursor's last touch of them; see `preventOverflowTooltips`.
    private var overflowTouch = OverflowTouchTracker()

    private var overflowStackReadDate: Date = .distantPast

    private static let overflowStackMaxAge: TimeInterval = 1

    private lazy var iconRevealer = IconRevealer(statusBar: statusBar, hostedSpacers: hostedSpacers) { [weak self] order, positions in
        self?.writeMenuBarAgentOrder(order, positions: positions) != nil
    }

    private var returnIconTask: Task<Void, Never>?

    /// Runs while the last icon goes back. A click meanwhile waits for it instead of being ignored.
    private var putBackTask: Task<Void, Never>?

    /// How long a clicked Popup Bar icon or its zone stays in the menu bar, if its menu is closed by then.
    private static let collapseDelayAfterPopupClick: Double = 5

    /// How often to check whether the menu of a clicked icon has closed.
    private static let popupPollInterval: Duration = .milliseconds(500)

    private var popupPanel: PopupBarPanel?
    private var lastToggleDate: Date = .distantPast

    public init() {
        zoneItems = ZoneItems()
        hostedSpacers = MenuBarSystem.current == .hosted ? HostedSpacerLayout(items: zoneItems) : nil
        spacers = hostedSpacers ?? WindowSpacerLayout(items: zoneItems)
        statusBar = StatusBarController(items: zoneItems, layout: spacers)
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
        hostedSpacers?.syncGaps(preferences.gaps)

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

        hostedSpacers?.onFillSpacerWillAppear = { [weak self] spacerKey in
            self?.saveFillSpacerPosition(besideSpacer: spacerKey) ?? false
        }

        hostedSpacers?.onHiddenSpacerWillReturn = { [weak self] in
            self?.undoSpacerDrift()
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
                await self?.placeNewItemsIfNeeded()
                await self?.rescueStrayShownItems()
                // A display may have been connected or disconnected.
                self?.hostedSpacers?.syncFillSpacers()
            }
        }

        watchdog.start()
        startStrayTooltipSweep()
        startProtectionIndicatorWatch()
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

        if preferences.autoCheckForUpdates {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await self?.checkForUpdates(interactive: false)
            }
        }
    }

    public func shutdown() {
        autoCollapseTask?.cancel()
        dragSettleTask?.cancel()
        gapSettleTask?.cancel()
        dragMonitor.stop()
        strayTooltipTask?.cancel()
        protectionIndicatorTask?.cancel()
        runningAppsObservation = nil
        MenuBarAgentLayout.removePositions(reservedItemKeys)
        watchdog.stop()
        popupPanel?.hidePanel()
        returnIconTask?.cancel()
        iconRevealer.putBackBeforeQuitting()
        updateWindowController.close()
        statusBar.resetAllSpacersForTermination()
    }

    public func refreshPermissions() {
        permissions = PermissionManager.currentStatus()
    }

    // MARK: - Permission Guide

    /// Decides whether the settings window shows the permission guide instead of its tabs.
    public func updatePermissionGuide() {
        refreshPermissions()
        isShowingPermissionGuide = !hasPostponedPermissionGuide && permissions.needsGuide(preferences: preferences)
    }

    /// Picks up grants made in System Settings, then does the alignment that launch had to skip without them.
    public func followPermissionGrants() async {
        let current = PermissionManager.currentStatus()
        guard current != permissions else { return }
        let isNewlyTrusted = current.canArrangeIcons && !permissions.canArrangeIcons
        permissions = current
        if isNewlyTrusted {
            await reconcileAndRefresh(trigger: "授权后对齐", quietIfClean: true, forceCapturePreviews: true, rescueOnly: false)
        }
    }

    /// macOS 27+: asks for access to the saved icon positions, then arranges the icons.
    public func requestLayoutAccess() async {
        guard chooseLayoutFolder() else { return }
        await followPermissionGrants()
    }

    private func chooseLayoutFolder() -> Bool {
        requestAccess(to: MenuBarAgentLayout.settingsFolder, message: t(.permLayoutPanelMessage))
    }

    /// Lets the user pick a protected folder; choosing it in an open panel is what grants access, also after a relaunch.
    /// - Returns: True when the right folder was chosen.
    private func requestAccess(to folder: URL, message: String) -> Bool {
        let folder = folder.standardizedFileURL
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.message = message
        panel.prompt = t(.protectionAccessAllow)
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK && panel.url?.standardizedFileURL.path == folder.path
    }

    public func closePermissionGuide() {
        if !permissions.canArrangeIcons {
            hasPostponedPermissionGuide = true
        } else if !permissions.screenRecordingGranted {
            preferences.skipsScreenRecording = true
        }
        isShowingPermissionGuide = false
    }

    public func refreshMenuBarSpacing() {
        menuBarSpacing = MenuBarSpacing.currentOverrides()
    }

    public func restoreMenuBarSpacingDefaults() {
        applyMenuBarSpacing(.system)
    }

    public func applyMenuBarSpacing(_ preset: MenuBarSpacingPreset) {
        if MenuBarSpacing.apply(preset) {
            menuBarSpacingPendingRelaunch = true
            menuBarAppRelaunchFailures = []
            log(.info, "菜单栏图标间距已设为「\(preset.localizedTitle(lang: .zhHans))」，相关 App 重启后生效")
        } else {
            log(.warning, "写入菜单栏图标间距失败")
        }
        refreshMenuBarSpacing()
    }

    /// Names of the apps a relaunch would quit and reopen.
    public func menuBarAppsToRelaunch() -> [String] {
        MenuBarAppRelauncher.candidates(owning: items).map { $0.localizedName ?? $0.bundleIdentifier ?? "\($0.processIdentifier)" }
    }

    /// Quits and reopens every third-party app owning a menu bar item, then BarTidy itself,
    /// so all of them read the new spacing. BarTidy stays running if any app refused to quit.
    public func relaunchMenuBarApps() {
        guard !isRelaunchingMenuBarApps else {
            return
        }
        isRelaunchingMenuBarApps = true
        let apps = MenuBarAppRelauncher.candidates(owning: items)
        Task { @MainActor in
            let failed = await MenuBarAppRelauncher.relaunch(apps)
            isRelaunchingMenuBarApps = false
            guard failed.isEmpty else {
                menuBarAppRelaunchFailures = failed
                log(.warning, "以下 App 未能重启：\(failed.joined(separator: "、"))")
                return
            }
            log(.info, "已重启 \(apps.count) 个菜单栏 App，正在重启 BarTidy")
            if !MenuBarAppRelauncher.relaunchSelf() {
                menuBarSpacingPendingRelaunch = false
                log(.warning, "BarTidy 无法自动重启，请手动重新打开以应用新间距")
            }
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            log(.warning, "开机自启设置失败（仅 .app 包支持）：\(error.localizedDescription)")
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    // MARK: - Global Shortcut

    public func setToggleShortcut(_ shortcut: GlobalShortcut?) {
        isToggleShortcutRejected = !toggleHotKey.register(shortcut)
        if isToggleShortcutRejected {
            resumeToggleShortcut()
        } else {
            preferences.toggleShortcut = shortcut
        }
    }

    public func suspendToggleShortcut() {
        isToggleShortcutRejected = false
        _ = toggleHotKey.register(nil)
    }

    public func resumeToggleShortcut() {
        if !toggleHotKey.register(preferences.toggleShortcut) {
            log(.warning, "全局快捷键 \(preferences.toggleShortcut?.displayName ?? "") 已被系统占用，暂时无法使用")
        }
    }

    // MARK: - Software Updates

    public func checkForUpdates(interactive: Bool) async {
        if case .checking = updateState { return }
        updateState = .checking
        let checker = self.updateChecker
        let current = currentVersionString
        let result = await checker.checkLatest(currentVersion: current)

        switch result {
        case .upToDate(let current):
            updateState = .upToDate(current: current.description)
            log(.info, "检查更新：已是最新版本 v\(current.description)")
            if interactive {
                presentUpdateAlert(result: result)
            }
        case .updateAvailable(_, let release):
            updateState = .available(release)
            log(.info, "发现新版本：v\(release.version.description)（当前 v\(current)）")
            if interactive {
                presentUpdateAlert(result: result)
            }
        case .failed(let message):
            updateState = .error(message)
            log(.warning, "检查更新失败：\(message)")
            if interactive {
                presentUpdateAlert(result: result)
            }
        }
    }

    public func copyBrewUpgradeCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(UpdateChecker.homebrewUpgradeCommand, forType: .string)
        copiedBrewCommand = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            self?.copiedBrewCommand = false
        }
    }

    public func openURL(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private func presentUpdateAlert(result: UpdateCheckResult) {
        updateWindowController.present(result: result, appState: self)
    }

    // MARK: - Live Physical Ordering (WYSIWYG Baseline)

    public func orderedItems(in section: MenuBarSection, matching query: String = "") -> [MenuBarItemSnapshot] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matching = items.filter { item in
            let liveSection: MenuBarSection = (item.currentSection == .alwaysHidden && !preferences.alwaysHiddenEnabled) ? .hidden : item.currentSection
            guard liveSection == section else { return false }
            if q.isEmpty { return true }
            return item.displayName.lowercased().contains(q)
                || item.ownerName.lowercased().contains(q)
                || (item.bundleIdentifier?.lowercased().contains(q) ?? false)
        }
        if isHostedMenuBar {
            // Hosted scans come ordered right to left by MenuBarAgent's saved positions; folded items only
            // carry the frame they were last seen at, so their frames cannot order them.
            return matching.reversed()
        }
        return LiveOrder.sorted(matching, settledKeys: settledKeys)
    }

    // MARK: - Draft Edit Mode (Zero-Flicker Local Reordering + Confirm to Apply)

    public func draftItems(in section: MenuBarSection, matching query: String = "") -> [MenuBarItemSnapshot] {
        let byKey = Dictionary(items.map { ($0.identity.persistenceKey, $0) }, uniquingKeysWith: { first, _ in first })
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let keys = draftOrder[section] ?? []
        return keys.compactMap { byKey[$0] }.filter { item in
            if q.isEmpty { return true }
            return item.displayName.lowercased().contains(q)
                || item.ownerName.lowercased().contains(q)
                || (item.bundleIdentifier?.lowercased().contains(q) ?? false)
        }
    }

    /// One tile of a Layout Manager strip.
    public enum DraftEntry: Identifiable {
        case item(MenuBarItemSnapshot)
        /// macOS 27+: where icons of new apps go.
        case newItemsMarker

        public var id: String {
            switch self {
            case .item(let item): return item.id
            case .newItemsMarker: return NewItemPlacement.markerKey
            }
        }
    }

    /// Draft items plus the new-apps marker, which is left out while filtering.
    public func draftEntries(in section: MenuBarSection, matching query: String = "") -> [DraftEntry] {
        let matching = Dictionary(draftItems(in: section, matching: query).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let isFiltering = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (draftOrder[section] ?? []).compactMap { key in
            if key == NewItemPlacement.markerKey {
                return isFiltering ? nil : .newItemsMarker
            }
            return matching[key].map(DraftEntry.item)
        }
    }

    public func syncDraftFromLive(force: Bool = false) {
        // An icon from a Popup Bar click is only out for a moment: applying a draft with its current place would keep it
        // there for good. Putting it back updates the draft.
        guard force || iconRevealer.revealedItem == nil else { return }
        if hasPendingDraftChanges && !force {
            let liveKeys = Set(items.map { $0.identity.persistenceKey }).union([NewItemPlacement.markerKey])
            var updated = draftOrder
            for sec in MenuBarSection.allCases {
                updated[sec] = (updated[sec] ?? []).filter { liveKeys.contains($0) }
            }
            let existing = Set(updated.values.flatMap { $0 })
            for item in items where !existing.contains(item.identity.persistenceKey) {
                let sec: MenuBarSection = (item.currentSection == .alwaysHidden && !preferences.alwaysHiddenEnabled) ? .hidden : item.currentSection
                updated[sec, default: []].append(item.identity.persistenceKey)
            }
            draftOrder = updated
            recomputeDraftDirtyFlag()
            return
        }

        draftOrder = liveSectionOrderMap()
        hasPendingDraftChanges = false
    }

    private func liveSectionOrderMap() -> [MenuBarSection: [String]] {
        var map: [MenuBarSection: [String]] = [.shown: [], .hidden: [], .alwaysHidden: []]
        for sec in MenuBarSection.allCases {
            map[sec] = orderedItems(in: sec).map { $0.identity.persistenceKey }
        }
        if isHostedMenuBar {
            let section = preferences.newItemsSection
            map[section] = NewItemPlacement.insertingMarker(
                into: map[section] ?? [],
                saved: preferences.sectionOrder[section.rawValue] ?? [],
                section: section
            )
        }
        return map
    }

    public func moveDraftItem(key: String, toSection destination: MenuBarSection, beforeKey: String? = nil) {
        guard key == NewItemPlacement.markerKey
                || items.first(where: { $0.identity.persistenceKey == key })?.isSystemImmovable == false else {
            return
        }
        let targetSec: MenuBarSection = (destination == .alwaysHidden && !preferences.alwaysHiddenEnabled) ? .hidden : destination

        var updated = draftOrder
        for sec in MenuBarSection.allCases {
            updated[sec]?.removeAll { $0 == key }
        }
        var list = updated[targetSec] ?? []
        if let beforeKey, let idx = list.firstIndex(of: beforeKey) {
            list.insert(key, at: idx)
        } else if targetSec == .shown,
                  let firstImmovableIdx = list.firstIndex(where: { k in
                      items.first(where: { $0.identity.persistenceKey == k })?.isSystemImmovable == true
                  }) {
            list.insert(key, at: firstImmovableIdx)
        } else {
            list.append(key)
        }
        updated[targetSec] = list
        draftOrder = updated
        recomputeDraftDirtyFlag()
    }

    public func nudgeDraftItem(_ item: MenuBarItemSnapshot, in section: MenuBarSection, direction: Int) {
        guard !item.isSystemImmovable else { return }
        var list = draftOrder[section] ?? []
        let key = item.identity.persistenceKey
        guard let idx = list.firstIndex(of: key) else { return }
        let targetIdx = idx + direction
        guard targetIdx >= 0, targetIdx < list.count else { return }
        if let targetItem = items.first(where: { $0.identity.persistenceKey == list[targetIdx] }),
           targetItem.isSystemImmovable {
            return
        }
        list.remove(at: idx)
        list.insert(key, at: targetIdx)
        draftOrder[section] = list
        recomputeDraftDirtyFlag()
    }

    // MARK: - Gaps Between Icons (macOS 27+)

    public var supportsGaps: Bool {
        isHostedMenuBar
    }

    /// Adds a gap at the left end of the Shown zone, in the menu bar right away and in the draft.
    public func addGap() {
        guard !isReconciling, let anchors = hostedSpacers?.anchors else { return }
        let gap = MenuBarGap()
        let positions = MenuBarAgentLayout.readPositions()
        // Saved before the status item exists, so it appears in its place.
        guard let key = hostedSpacers?.agentKey(of: gap),
              let order = MenuBarAgentLayout.order(
                moving: [key: .shown], in: MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions), anchors: anchors
              ),
              writeMenuBarAgentOrder(order, positions: positions) != nil else {
            log(.warning, "写入系统菜单栏位置失败，未添加间隔")
            return
        }
        var updated = preferences
        updated.gaps.append(gap)
        updated.itemRules[gap.persistenceKey] = .shown
        preferences = updated
        refreshItemsOnly()
        if hasPendingDraftChanges, let first = draftOrder[.shown]?.first(where: { $0 != gap.persistenceKey }) {
            moveDraftItem(key: gap.persistenceKey, toSection: .shown, beforeKey: first)
        }
    }

    private func refreshOnceGapsSettle() {
        gapSettleTask?.cancel()
        gapSettleTask = Task { [weak self] in
            try? await Task.sleep(for: Self.gapSettleDelay)
            guard !Task.isCancelled else { return }
            self?.refreshItemsOnly()
        }
    }

    public func removeGap(_ gap: MenuBarGap) {
        guard !isReconciling else { return }
        var updated = preferences
        updated.gaps.removeAll { $0.id == gap.id }
        updated.itemRules[gap.persistenceKey] = nil
        updated.sectionOrder = updated.sectionOrder.mapValues { $0.filter { $0 != gap.persistenceKey } }
        preferences = updated
        if let key = hostedSpacers?.agentKey(of: gap) {
            MenuBarAgentLayout.removePositions([key])
        }
        refreshItemsOnly()
    }

    /// Sorts a strip by name. Fixed icons, gaps and the new-apps marker keep their slots.
    public func sortDraft(in section: MenuBarSection, ascending: Bool) {
        let names = Dictionary(
            items.filter { !$0.isSystemImmovable && !$0.isGap }.map { ($0.identity.persistenceKey, $0.displayName) },
            uniquingKeysWith: { first, _ in first }
        )
        draftOrder[section] = DraftSorter.sorted(draftOrder[section] ?? [], names: names, ascending: ascending)
        recomputeDraftDirtyFlag()
    }

    /// How many more icons fit into the Shown zone with the current draft, or nil when unknown.
    public func remainingShownIcons() -> Int? {
        statusBar.statusItemLeadingEdge().flatMap { edge in
            ShownZoneRoom.remainingIcons(
                items: items, draftShown: draftOrder[.shown] ?? [], toggleFrame: spacers.toggleSlotFrame, leadingEdge: edge
            )
        }
    }

    public func discardDraftChanges() {
        Task {
            await returnRevealedIcon()
            syncDraftFromLive(force: true)
        }
    }

    private func recomputeDraftDirtyFlag() {
        let live = liveSectionOrderMap()
        hasPendingDraftChanges = (live != draftOrder)
    }

    /// Commits the user's edited draft layout to the real macOS menu bar in a single minimal-diff batch.
    public func applyDraftChanges() async {
        guard !isReconciling else { return }
        await returnRevealedIcon()
        refreshPermissions()

        // 1. Persist desired rules & order.
        var updatedPrefs = preferences
        for sec in MenuBarSection.allCases {
            let keys = draftOrder[sec] ?? []
            updatedPrefs.sectionOrder[sec.rawValue] = keys
            if keys.contains(NewItemPlacement.markerKey) {
                updatedPrefs.defaultSectionForNewItems = sec
            }
            for key in keys {
                if let item = items.first(where: { $0.identity.persistenceKey == key }), !item.isSystemImmovable {
                    updatedPrefs.itemRules[key] = sec
                }
            }
        }
        preferences = updatedPrefs
        reconciler.resetAllBackoffs()

        guard permissions.accessibilityGranted else {
            log(.warning, "布局规则已保存，但尚未授予「辅助功能」权限，无法同步移动顶部菜单栏图标")
            return
        }

        if isHostedMenuBar {
            if !permissions.layoutAccessGranted, chooseLayoutFolder() {
                refreshPermissions()
            }
            guard permissions.layoutAccessGranted else {
                log(.warning, "布局规则已保存，但没有菜单栏布局的访问权限，无法移动图标")
                return
            }
            await applyDraftThroughMenuBarAgent()
            return
        }

        let immovableKeys = Set(items.filter { $0.isSystemImmovable }.map { $0.identity.persistenceKey })
        // Lock each planned persistenceKey to its concrete CGWindowID before moving,
        // so multi-instance apps (e.g. dual QQ #0/#1) never swap identities mid-batch when re-scanned.
        let plannedWindowIDByKey: [String: CGWindowID] = Dictionary(
            items.map { ($0.identity.persistenceKey, $0.windowID) },
            uniquingKeysWith: { first, _ in first }
        )
        let liveMap = liveSectionOrderMap()
        let steps = LayoutDiffPlanner.planMinimalMoves(
            liveSections: liveMap,
            draftSections: draftOrder,
            immovableKeys: immovableKeys
        )

        guard !steps.isEmpty else {
            hasPendingDraftChanges = false
            log(.info, "菜单栏已与目标布局一致，无需移动")
            return
        }

        isReconciling = true
        defer {
            isReconciling = false
            applyProgressText = nil
        }

        let prevHidden = isHiddenExpanded
        let prevAlways = isAlwaysHiddenExpanded

        applyProgressText = t(.progressPreparing)
        statusBar.setExpanded(hidden: true, alwaysHidden: preferences.alwaysHiddenEnabled, forMovingAnchor: true)
        syncExpansionPublishedState()
        await waitForSpacers(atLeast: 250_000_000)

        func resolveLiveItem(forKey key: String, in liveItems: [MenuBarItemSnapshot]) -> MenuBarItemSnapshot? {
            if let wid = plannedWindowIDByKey[key],
               let byWindow = liveItems.first(where: { $0.windowID == wid }) {
                return byWindow
            }
            return liveItems.first(where: { $0.identity.persistenceKey == key })
        }

        let plannedItems = items
        var moves: [ZoneMove] = []
        for (idx, step) in steps.enumerated() {
            applyProgressText = tf(.progressApplyingFormat, idx + 1, steps.count)

            let geometry = statusBar.currentGeometry()
            let liveItems = scanMovableItems()
            let neighbor = step.beforeItemKey.flatMap { resolveLiveItem(forKey: $0, in: liveItems) }
            let plannedNeighbor = step.beforeItemKey.flatMap { resolveLiveItem(forKey: $0, in: plannedItems) }
            guard SectionClassifier.isGeometryConsistent(geometry),
                  let liveItem = resolveLiveItem(forKey: step.itemKey, in: liveItems),
                  neighbor != nil || plannedNeighbor == nil else {
                // Covered by app menus, or next to an icon that is; `finish` moves it.
                if let item = resolveLiveItem(forKey: step.itemKey, in: plannedItems) {
                    moves.append(ZoneMove(item: item, section: step.destinationSection, neighborID: plannedNeighbor?.windowID, dragOutcome: nil))
                }
                continue
            }

            let targetPoint: CGPoint?
            if let neighbor, !neighbor.isOffscreen {
                if liveItem.currentSection == step.destinationSection,
                   liveItem.frame.maxX <= neighbor.frame.minX + 4,
                   neighbor.frame.minX - liveItem.frame.maxX <= 10 {
                    targetPoint = nil
                } else {
                    targetPoint = CGPoint(x: max(geometry.screenBounds.minX + 16, neighbor.frame.minX - 4), y: neighbor.frame.midY)
                }
            } else if liveItem.currentSection == step.destinationSection && !liveItem.isOffscreen {
                // Intra-section move to the rightmost movable slot of this section (nil if already rightmost).
                targetPoint = SectionClassifier.intraSectionRightmostDropPoint(
                    for: step.destinationSection,
                    movingWindowID: liveItem.windowID,
                    liveItems: liveItems,
                    geometry: geometry
                )
            } else {
                // Cross-section move into destinationSection: use full touching-spacer-safe anchor geometry.
                targetPoint = SectionClassifier.dropPoint(for: step.destinationSection, geometry: geometry)
            }

            // Without a drop point the icon already seems to be in place; `finish` checks that.
            var outcome = IconMoveOutcome.moved(newFrame: liveItem.frame)
            if let targetPoint {
                outcome = await drag(liveItem, to: targetPoint, screenBounds: geometry.screenBounds)
            }
            moves.append(ZoneMove(item: liveItem, section: step.destinationSection, neighborID: neighbor?.windowID, dragOutcome: outcome))
        }

        if permissions.screenRecordingGranted {
            await captureIcons(of: scanCurrentItems())
        }

        statusBar.setExpanded(hidden: false, alwaysHidden: false)
        await waitForSpacers(atLeast: 200_000_000)
        var failedCount = 0
        for move in moves {
            let outcome = await finish(move)
            reconciler.recordMoveOutcome(for: move.item.identity, outcome: outcome)
            if case .moved = outcome {
                log(.info, "已应用：\(move.item.displayName) → \(move.section.displayTitle)")
            } else {
                failedCount += 1
                log(.warning, "移动 \(move.item.displayName) 未完全生效：\(outcome)")
            }
        }

        statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
        syncExpansionPublishedState()
        if prevHidden || prevAlways {
            await waitForSpacers(atLeast: 200_000_000)
        }

        self.items = scanCurrentItems()
        syncDraftFromLive(force: true)
        if failedCount == 0 {
            log(.healed, "布局应用完成（共处理 \(steps.count) 步调整）")
        } else {
            log(.warning, "布局应用未完成（共 \(steps.count) 步，\(failedCount) 步未生效），可再次点击应用重试")
        }
    }

    // MARK: - Rock-Solid Expand / Collapse & Zero-Flicker Popup Bar

    public func handleToggleAction(includeAlwaysHidden: Bool) async {
        // Reconcile / apply / preview refresh restore their own saved expansion state when they finish,
        // which would silently undo a toggle made mid-operation.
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
            guard let edge = spacers.leadingEdge else { return false }
            return !ShownZoneRoom.hiddenZoneFits(
                items: items,
                toggleFrame: spacers.toggleSlotFrame,
                hiddenSpacerFrame: spacers.hiddenSpacerWindowFrame,
                spacerWidth: spacers.openedSpacerWidth(includingAlwaysHidden: includingAlwaysHidden),
                leadingEdge: edge,
                zones: includingAlwaysHidden ? [.hidden, .alwaysHidden] : [.hidden]
            )
        }
    }

    public func showPopupBarInstant(includingAlwaysHidden: Bool = false) {
        if items.isEmpty {
            refreshItemsOnly()
        }
        if popupPanel == nil {
            popupPanel = PopupBarPanel(appState: self)
        }
        popupShowsAlwaysHidden = includingAlwaysHidden
        isPopupBarVisible = true
        popupPanel?.show(anchoredTo: statusBar.toggleScreenFrameAppKit())

        if permissions.screenRecordingGranted {
            popupRefreshTask?.cancel()
            popupRefreshTask = Task { @MainActor [weak self] in await self?.refreshPopupBarIcons() }
        }
    }

    /// Runs while the Popup Bar is already on screen, so it must not block the main thread.
    private func refreshPopupBarIcons() async {
        guard isHostedMenuBar else {
            // macOS 26 refuses to capture hidden icons, and trying can swallow the next click on the menu bar.
            guard WindowMenuBarTraits.current.capturesHiddenIcons else { return }
            await captureIcons(of: orderedItems(in: .hidden) + (popupShowsAlwaysHidden ? orderedItems(in: .alwaysHidden) : []))
            return
        }
        // On the hosted bar, items folded since the last scan still carry their old frames; rescan so they are marked
        // offscreen. They keep their cached icons: folded ones cannot be captured, and macOS sometimes drops a click on
        // the menu bar right after it was captured.
        let ownPID = getpid()
        let entries = await Task.detached(priority: .userInitiated) {
            HostedMenuBarReader.readVisibleEntries(excluding: ownPID)
        }.value
        // Outdated once a zone opened or icons moved in the meantime.
        guard !Task.isCancelled, isPopupBarVisible, !isHiddenExpanded, !isReconciling else { return }
        items = scanCurrentItems(hostedEntries: entries)
    }

    private func captureIcons(of items: [MenuBarItemSnapshot]) async {
        for (key, icon) in await captureEngine.captureIcons(for: items) {
            itemIcons[key] = icon
        }
        if captureEngine.hasTimedOut {
            log(.warning, "系统截图服务没有响应，图标预览改用已保存的图标或应用图标")
        }
    }

    public func hidePopupBar() {
        popupRefreshTask?.cancel()
        popupPanel?.hidePanel()
        isPopupBarVisible = false
    }

    public func collapseAll() {
        autoCollapseTask?.cancel()
        hidePopupBar()
        setExpansionState(hidden: false, alwaysHidden: false)
    }

    // MARK: - Click Forwarding from Popup Bar

    public func forwardPopupClick(to item: MenuBarItemSnapshot, clickType: ForwardedClickType = .leftClick) async {
        refreshPermissions()
        guard permissions.accessibilityGranted else {
            log(.warning, "点击转发需要“辅助功能”权限，请先在设置中授权")
            PermissionManager.requestAccessibility()
            return
        }

        hidePopupBar()
        // Scheduled for the last icon; it would meet this one before its menu is open.
        returnIconTask?.cancel()
        await returnRevealedIcon()
        rememberWindowsBeforeExpansion()
        if await revealAlone(item) {
            await forwardClick(clickType, to: item)
            if preferences.collapseAfterPopupClick {
                scheduleIconReturn()
            }
            return
        }

        let needAlways = (item.currentSection == .alwaysHidden)
        statusBar.setExpanded(hidden: true, alwaysHidden: needAlways)
        syncExpansionPublishedState()

        let target: MenuBarItemSnapshot
        if isHostedMenuBar {
            // Its ID survives folding, so there is no need to scan every app first.
            target = item
            await Self.bringIntoHostedBar(item)
        } else {
            await waitForSpacers(atLeast: 150_000_000)
            let freshItems = scanCurrentItems()
            self.items = freshItems
            // Prefer the exact window so multi-instance apps never receive a click meant for a sibling instance.
            target = freshItems.first(where: { $0.windowID == item.windowID })
                ?? freshItems.first(where: { $0.identity == item.identity })
                ?? item
        }
        await forwardClick(clickType, to: target)

        if preferences.collapseAfterPopupClick {
            scheduleAutoCollapseIfNeeded(customDelay: Self.collapseDelayAfterPopupClick)
        }
    }

    private func forwardClick(_ clickType: ForwardedClickType, to target: MenuBarItemSnapshot) async {
        let forwarderRef = self.clickForwarder
        let bounds = statusBar.currentGeometry().screenBounds
        let liveFrame = isHostedMenuBar ? HostedMenuBarScanner.liveFrame : WindowMenuBarScanner.liveFrame
        let ok = await Task.detached(priority: .userInitiated) {
            forwarderRef.forwardClick(to: target, clickType: clickType, screenBounds: bounds, liveFrame: liveFrame)
        }.value

        if ok {
            log(.info, "已转发点击至 \(target.displayName)")
        } else {
            log(.warning, "无法转发点击至 \(target.displayName)（图标可能不在屏幕可视范围内）")
        }
    }

    /// Brings a single hidden icon into the menu bar while the others stay hidden.
    /// - Returns: False when that did not work, so its whole zone has to open.
    private func revealAlone(_ item: MenuBarItemSnapshot) async -> Bool {
        guard !isReconciling, !isHiddenExpanded, !isAlwaysHiddenExpanded, !item.isSystemImmovable else { return false }
        // macOS 27 tells several unnamed icons of one app apart only by their order, so a single one cannot be recognized.
        guard !isHostedMenuBar || item.identity.hintTitle != nil
                || !items.contains(where: { $0.id != item.id && $0.identity.ownerKey == item.identity.ownerKey }) else {
            return false
        }
        isReconciling = true
        defer { isReconciling = false }
        let hasRoom = ShownZoneRoom.hiddenZoneFits(
            items: items.filter { $0.currentSection == .shown || $0.id == item.id },
            toggleFrame: spacers.toggleSlotFrame,
            hiddenSpacerFrame: spacers.hiddenSpacerWindowFrame,
            spacerWidth: 0,
            leadingEdge: spacers.leadingEdge ?? 0,
            zones: [item.currentSection]
        )
        let isRevealed = await iconRevealer.reveal(item, besideToggle: !hasRoom)
        if !isRevealed {
            log(.warning, "无法单独移出 \(item.displayName)，改为展开整个分区")
        }
        return isRevealed
    }

    /// Puts the icon back once its menu or popover is closed, the cursor has left the menu bar and the user is done with
    /// its app: reading a message there is what clears a badge on the icon.
    private func scheduleIconReturn() {
        returnIconTask?.cancel()
        returnIconTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.collapseDelayAfterPopupClick))
            while !Task.isCancelled {
                guard let self, let item = self.iconRevealer.revealedItem else { return }
                if !self.isReconciling, !Self.isOwnerFrontmost(of: item), self.isMenuBarIdle {
                    await self.recaptureVisibleIcons { $0.identity == item.identity }
                    guard !Task.isCancelled, self.iconRevealer.revealedItem?.id == item.id else { return }
                    if self.isMenuBarIdle {
                        await self.returnRevealedIcon()
                    }
                }
                try? await Task.sleep(for: Self.popupPollInterval)
            }
        }
    }

    private static func isOwnerFrontmost(of item: MenuBarItemSnapshot) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        return app.processIdentifier == item.pid || app.bundleIdentifier == item.identity.ownerKey
    }

    /// Updates the pictures of icons that are about to be hidden. macOS 27 does not draw hidden icons and macOS 26 refuses
    /// to capture them, so the Popup Bar would go on showing an old badge.
    private func recaptureVisibleIcons(where isIncluded: (MenuBarItemSnapshot) -> Bool) async {
        guard permissions.screenRecordingGranted else { return }
        await captureIcons(of: scanCurrentItems().filter { !$0.isOffscreen && isIncluded($0) })
    }

    /// Whether moving an icon now would not get in the way of the user.
    private var isMenuBarIdle: Bool {
        // With a context menu of the Layout Manager open, updating the tiles would void the choice made in it.
        NSEvent.pressedMouseButtons == 0 && !Self.isCursorNearMenuBar() && RunLoop.main.currentMode != .eventTracking
            && !isStatusItemPopupOpen()
    }

    /// Puts back icons that stayed in the bar after a click in the Popup Bar, mostly because their app quit and is running again.
    /// - Returns: Whether an icon moved.
    private func returnStrayIcons(_ items: [MenuBarItemSnapshot]) async -> Bool {
        guard permissions.accessibilityGranted, isMenuBarIdle else { return false }
        let returned = await iconRevealer.returnStrays(items)
        returned.forEach { log(.info, "\($0.displayName) 已放回原分区") }
        return !returned.isEmpty
    }

    /// Puts the icon from the last Popup Bar click back into its hidden zone.
    private func returnRevealedIcon() async {
        if putBackTask == nil, !isReconciling, let item = iconRevealer.revealedItem {
            isReconciling = true
            // A task of its own, so that canceling the caller does not cut it short.
            putBackTask = Task { await putBack(item) }
        }
        await putBackTask?.value
    }

    private func putBack(_ item: MenuBarItemSnapshot) async {
        defer { (isReconciling, putBackTask) = (false, nil) }
        if await !iconRevealer.putBack() {
            log(.warning, "\(item.displayName) 未能放回原分区")
        }
        if items.first(where: { $0.id == item.id })?.currentSection != item.currentSection {
            refreshItemsOnly()
        }
    }

    /// macOS 27+: waits until an icon of the opening zone rests in the menu bar. One that does not fit stays folded
    /// behind the system «, which is opened for it; macOS closes « again when the zone collapses.
    private nonisolated static func bringIntoHostedBar(_ item: MenuBarItemSnapshot) async {
        await Task.detached(priority: .userInitiated) {
            var previous: CGRect?
            for _ in 0..<revealPollCount {
                try? await Task.sleep(nanoseconds: revealPollInterval)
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
    }

    // MARK: - Rescue & Refresh

    public func rescueAllIconsNow() async {
        log(.healed, "执行一键自愈：重置退避记录并全面扫描菜单栏")
        reconciler.resetAllBackoffs()
        captureEngine.clearCache()
        await reconcileAndRefresh(trigger: "用户手动自愈", forceCapturePreviews: true, rescueOnly: false)
    }

    public func refreshWithPreviews() async {
        guard !isReconciling else { return }
        await returnRevealedIcon()
        isReconciling = true
        defer { isReconciling = false }
        await performPreviewRefresh()
    }

    /// Temporarily expands all zones to capture previews, then restores the previous expansion state.
    /// Callers must hold `isReconciling` so toggles cannot interleave with the restore.
    private func performPreviewRefresh() async {
        let prevHidden = isHiddenExpanded
        let prevAlways = isAlwaysHiddenExpanded

        statusBar.setExpanded(hidden: true, alwaysHidden: preferences.alwaysHiddenEnabled)
        // macOS 27 slides the icons in for about 0.35 s and reports their final frames meanwhile.
        await waitForSpacers(atLeast: isHostedMenuBar ? Self.menuBarAgentSettleDelay : 180_000_000)

        // macOS 27+: items that still do not fit are folded into the system «; open it briefly so they are
        // listed and captured too.
        let peekedOverflow = isHostedMenuBar && HostedMenuBarReader.setOverflowExpanded(true)
        if peekedOverflow {
            try? await Task.sleep(nanoseconds: Self.overflowPeekDelay)
        }
        hasPeekedOverflow = true

        let scanned = scanCurrentItems()
        self.items = scanned
        await captureIcons(of: scanned)

        if peekedOverflow {
            HostedMenuBarReader.setOverflowExpanded(false)
        }

        statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
        syncExpansionPublishedState()
        await waitForSpacers(atLeast: 120_000_000)
        self.items = scanCurrentItems()
        syncDraftFromLive(force: false)
    }

    /// Icon drawn for an item in the Layout Manager and Popup Bar, honoring the user's icon style.
    public func displayIcon(for item: MenuBarItemSnapshot) -> CapturedMenuItemIcon? {
        if preferences.iconStyle == .appIcon {
            return captureEngine.fallbackIcon(for: item)
        }
        return itemIcons[item.identity.persistenceKey]
    }

    public func refreshItemsOnly() {
        self.items = scanCurrentItems()
        for item in items where itemIcons[item.identity.persistenceKey] == nil {
            itemIcons[item.identity.persistenceKey] = captureEngine.cachedIcon(for: item) ?? captureEngine.fallbackIcon(for: item)
        }
        syncDraftFromLive(force: false)
    }

    // MARK: - Self-Healing Reconciler Loop

    /// macOS 14-26: rescues Shown icons that slipped into a hidden zone although no app started or quit, for example
    /// when an app creates its icon anew. macOS 27 keeps icons in place by itself.
    private func rescueStrayShownItems() async {
        // A rescue opens the zones and drags with the cursor, so it waits while the user is at the menu bar.
        guard !isHostedMenuBar, permissions.accessibilityGranted, !isHiddenExpanded, !isAlwaysHiddenExpanded,
              !isPopupBarVisible, !isMenuBarDragActive, NSEvent.pressedMouseButtons == 0,
              !Self.isCursorNearMenuBar(), !isStatusItemPopupOpen() else {
            return
        }
        await reconcileAndRefresh(trigger: "定时检查", quietIfClean: true, rescueOnly: true, isPeriodic: true)
    }

    public func reconcileAndRefresh(
        trigger: String,
        quietIfClean: Bool = false,
        forceCapturePreviews: Bool = false,
        rescueOnly: Bool = false,
        isPeriodic: Bool = false
    ) async {
        guard !isReconciling else { return }
        if !rescueOnly {
            // A rescue only concerns Shown icons, so it need not close the menu the user has open.
            await returnRevealedIcon()
        }
        isReconciling = true
        defer { isReconciling = false }

        refreshPermissions()
        let initialGeometry = statusBar.currentGeometry()
        var initialItems = scanCurrentItems()
        if rescueOnly, await returnStrayIcons(initialItems) {
            initialItems = scanCurrentItems()
        }
        self.items = initialItems

        for item in initialItems where itemIcons[item.identity.persistenceKey] == nil {
            itemIcons[item.identity.persistenceKey] = captureEngine.cachedIcon(for: item) ?? captureEngine.fallbackIcon(for: item)
        }

        let plan = reconciler.planActions(
            items: initialItems.filter { !$0.isCoveredByMenus },
            preferences: preferences,
            geometry: initialGeometry,
            rescueOnly: rescueOnly,
            isPeriodic: isPeriodic
        )

        if plan.actions.isEmpty {
            if forceCapturePreviews {
                await performPreviewRefresh()
            } else {
                syncDraftFromLive(force: false)
                if !quietIfClean {
                    log(.info, "[\(trigger)] 扫描完成：共 \(initialItems.count) 个图标，全部处于预期分区")
                }
            }
            return
        }

        guard permissions.accessibilityGranted else {
            syncDraftFromLive(force: false)
            if !quietIfClean {
                log(.warning, "[\(trigger)] 检测到 \(plan.actions.count) 个错位/被隐藏图标，但尚未授予“辅助功能”权限")
            }
            return
        }

        if isHostedMenuBar {
            await reconcileThroughMenuBarAgent(plan.actions, trigger: trigger, forceCapturePreviews: forceCapturePreviews)
            return
        }

        if rescueOnly {
            plan.actions.forEach { reconciler.recordRescueAttempt(for: $0.item.identity) }
        }

        let prevHidden = isHiddenExpanded
        let prevAlways = isAlwaysHiddenExpanded

        if plan.needsTemporaryExpand {
            statusBar.setExpanded(hidden: true, alwaysHidden: preferences.alwaysHiddenEnabled, forMovingAnchor: true)
            await waitForSpacers(atLeast: 240_000_000)
        }

        // Icons missing here are covered by app menus or stand on the wrong side of a spacer; `finish` moves them.
        let draggable = SectionClassifier.isGeometryConsistent(statusBar.currentGeometry())
            ? Dictionary(scanMovableItems().map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
            : [:]

        var moves: [(action: ReconcileAction, move: ZoneMove)] = []
        for action in plan.actions {
            guard let liveItem = draggable[action.item.identity] else {
                moves.append((action, ZoneMove(item: action.item, section: action.destination, dragOutcome: nil)))
                continue
            }
            // Every completed move shifts the spacers, so re-read their frames before computing the next drop point.
            let geometry = statusBar.currentGeometry()
            guard SectionClassifier.isGeometryConsistent(geometry) else {
                log(.warning, "[\(trigger)] 隔板几何异常，提前结束本次归位")
                break
            }
            guard let dropPoint = SectionClassifier.dropPoint(for: action.destination, geometry: geometry) else {
                continue
            }

            let outcome = await drag(liveItem, to: dropPoint, screenBounds: geometry.screenBounds)
            moves.append((action, ZoneMove(item: liveItem, section: action.destination, dragOutcome: outcome)))
        }

        if forceCapturePreviews && permissions.screenRecordingGranted {
            await captureIcons(of: scanCurrentItems())
        }

        if plan.needsTemporaryExpand {
            statusBar.setExpanded(hidden: false, alwaysHidden: false)
            await waitForSpacers(atLeast: 180_000_000)
        }

        for (action, move) in moves {
            let liveItem = move.item
            let outcome = await finish(move)
            reconciler.recordMoveOutcome(for: liveItem.identity, outcome: outcome)

            switch outcome {
            case .moved:
                let tag: DiagnosticEvent.Level = (action.reason == .rescuedRelaunchedApp) ? .healed : .info
                let verb = (action.reason == .rescuedRelaunchedApp) ? "自动捞回" : "已归位"
                log(tag, "[\(trigger)] \(verb) \(liveItem.displayName) → \(action.destination.displayTitle)")
            case .skippedUserInteracting:
                log(.info, "[\(trigger)] 检测到用户正在操作鼠标，稍后重试归位 \(liveItem.displayName)")
            case .failedDidNotMove:
                log(.warning, "[\(trigger)] \(liveItem.displayName) 未响应 ⌘+拖拽，已加入退避重试队列")
            default:
                log(.warning, "[\(trigger)] 移动 \(liveItem.displayName) 返回状态：\(outcome)")
            }
        }

        if plan.needsTemporaryExpand {
            statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
            syncExpansionPublishedState()
            if prevHidden || prevAlways {
                await waitForSpacers(atLeast: 180_000_000)
            }
        }

        self.items = scanCurrentItems()
        syncDraftFromLive(force: false)
    }

    // MARK: - macOS 27+ MenuBarAgent positions

    /// macOS 27+: whether the Layout Manager still needs one full scan, since folded items are only listed
    /// after they have been seen once.
    public var needsOverflowPeek: Bool {
        !hasPeekedOverflow && isHostedMenuBar
    }

    /// macOS 27+: applies the draft by rewriting MenuBarAgent's saved positions in one write, which also
    /// moves items folded into the « overflow that Cmd+drag cannot reach.
    private func applyDraftThroughMenuBarAgent() async {
        guard let anchors = hostedSpacers?.anchors else { return }
        isReconciling = true
        defer {
            isReconciling = false
            applyProgressText = nil
        }
        applyProgressText = t(.progressPreparing)

        // Scans in between may sync the draft to a layout that is only half applied.
        let wanted = draftOrder
        var agentKeys: [String: String] = [:]
        var changed = 0
        for attempt in 1...Self.maxApplyAttempts {
            agentKeys = Dictionary(
                items.compactMap { item in item.menuBarAgentKey.map { (item.identity.persistenceKey, $0) } },
                uniquingKeysWith: { first, _ in first }
            )
            let positions = MenuBarAgentLayout.readPositions()
            let order = MenuBarAgentLayout.order(
                draft: wanted,
                agentKeys: agentKeys,
                anchors: anchors,
                toggleKey: hostedSpacers?.toggleKey,
                positions: positions
            )
            guard let written = writeMenuBarAgentOrder(order, positions: positions) else {
                log(.warning, "写入系统菜单栏位置失败，布局未应用")
                return
            }
            changed += written
            if written > 0 {
                await restartMenuBarAgentToApplyLayout(ignoringCooldown: attempt > 1)
            }
            try? await Task.sleep(nanoseconds: Self.menuBarAgentSettleDelay)

            // Where an icon ended up shows whether it uses the key it was assumed to use. If not, move it again.
            let uncertain = items.filter { !$0.alternateAgentKeys.isEmpty }.map(\.identity.persistenceKey)
            guard written > 0, !uncertain.isEmpty else { break }
            await scanWithZonesOpen()
            let found = Dictionary(items.map { ($0.identity.persistenceKey, $0.menuBarAgentKey) }, uniquingKeysWith: { first, _ in first })
            guard uncertain.contains(where: { found[$0] != agentKeys[$0] }) else { break }
        }

        items = scanCurrentItems()
        let misplaced = items.filter { item in
            agentKeys[item.identity.persistenceKey] != nil
                && wanted[item.currentSection]?.contains(item.identity.persistenceKey) == false
        }
        let unmovable = wanted.values.joined().filter { $0 != NewItemPlacement.markerKey && agentKeys[$0] == nil }.count
        if misplaced.isEmpty {
            log(.healed, "布局应用完成（改写 \(changed) 个系统位置）")
        } else {
            log(.warning, "布局应用后仍有 \(misplaced.count) 个图标不在目标分区：\(misplaced.map(\.displayName).joined(separator: "、"))")
        }
        if unmovable > 0 {
            log(.warning, "\(unmovable) 个图标没有系统位置记录，无法移动")
        }
        syncDraftFromLive(force: true)
    }

    /// Lists the icons of all zones with the spacers between them, then puts the zones back.
    private func scanWithZonesOpen() async {
        let (wasHiddenExpanded, wasAlwaysHiddenExpanded) = (isHiddenExpanded, isAlwaysHiddenExpanded)
        statusBar.setExpanded(hidden: true, alwaysHidden: preferences.alwaysHiddenEnabled, forMovingAnchor: true)
        await waitForSpacers(atLeast: Self.menuBarAgentSettleDelay)
        items = scanCurrentItems()
        statusBar.setExpanded(hidden: wasHiddenExpanded, alwaysHidden: wasAlwaysHiddenExpanded)
        syncExpansionPublishedState()
    }

    /// macOS 27+: moves misplaced items into their zones by rewriting MenuBarAgent's saved positions.
    /// Items folded into the « overflow by a crowded bar but already in the right zone are left alone.
    private func reconcileThroughMenuBarAgent(_ actions: [ReconcileAction], trigger: String, forceCapturePreviews: Bool) async {
        // Icons without a rule are left alone: new ones are placed by `placeNewItemsIfNeeded`, and MenuBarAgent
        // remembers where the user put the others.
        let pending = actions.filter {
            $0.item.currentSection != $0.destination && $0.item.menuBarAgentKey != nil
                && preferences.explicitRule(for: $0.item.identity) != nil
        }
        if !pending.isEmpty, permissions.layoutAccessGranted, let anchors = hostedSpacers?.anchors {
            let positions = MenuBarAgentLayout.readPositions()
            // Order against every saved key, so a move lands right next to the spacer even when the zone's
            // other items have not been seen since launch.
            let keys = Set(positions.keys)
            let moves = Dictionary(pending.map { ($0.item.menuBarAgentKey!, $0.destination) }, uniquingKeysWith: { first, _ in first })

            if let order = MenuBarAgentLayout.order(moving: moves, in: MenuBarAgentLayout.currentOrder(of: keys, positions: positions), anchors: anchors),
               let changed = writeMenuBarAgentOrder(order, positions: positions) {
                if changed > 0 {
                    await restartMenuBarAgentToApplyLayout()
                }
                try? await Task.sleep(nanoseconds: Self.menuBarAgentSettleDelay)
                items = scanCurrentItems()
                for action in pending {
                    let live = items.first { $0.identity == action.item.identity }
                    if let live, live.currentSection == action.destination {
                        reconciler.recordMoveOutcome(for: action.item.identity, outcome: .moved(newFrame: live.frame))
                        let verb = (action.reason == .rescuedRelaunchedApp) ? "自动捞回" : "已归位"
                        log(action.reason == .rescuedRelaunchedApp ? .healed : .info, "[\(trigger)] \(verb) \(action.item.displayName) → \(action.destination.displayTitle)")
                    } else {
                        reconciler.recordMoveOutcome(for: action.item.identity, outcome: .failedDidNotMove(before: action.item.frame, after: live?.frame ?? action.item.frame))
                        log(.warning, "[\(trigger)] \(action.item.displayName) 未能移到\(action.destination.displayTitle)，已加入退避重试队列")
                    }
                }
            } else {
                log(.warning, "[\(trigger)] 写入系统菜单栏位置失败，本次归位跳过")
            }
        }

        if forceCapturePreviews {
            await performPreviewRefresh()
        } else {
            syncDraftFromLive(force: false)
        }
    }

    /// macOS 27+: moves icons of apps never seen before to the Layout Manager's marker, once per icon.
    private func placeNewItemsIfNeeded() async {
        guard !isReconciling, hasPeekedOverflow, permissions.accessibilityGranted, isHostedMenuBar,
              NSEvent.pressedMouseButtons == 0, let anchors = hostedSpacers?.anchors else {
            return
        }
        var positions = MenuBarAgentLayout.readPositions()
        guard !positions.isEmpty else { return }
        // Compared on every tick because macOS posts no launch notification for LSUIElement apps, which most
        // menu bar apps are.
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy != .prohibited && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
        let running = Set(apps.compactMap(\.bundleIdentifier))

        guard let knownKeys = preferences.knownMenuBarAgentKeys else {
            // First run: everything already here is the user's existing layout.
            var updated = preferences
            updated.knownMenuBarAgentKeys = positions.keys.sorted()
            updated.appsCheckedForNewItems = running.union(positions.keys.compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:))).sorted()
            preferences = updated
            return
        }

        // Published, so it is set only when there is work: this runs on every periodic tick.
        defer {
            if isReconciling { isReconciling = false }
        }
        let settled = apps.filter { Date().timeIntervalSince($0.launchDate ?? .distantPast) >= Self.newItemCreationDelay }
        confirmReservedItems()
        let previous = positionsBeforeNewItems ?? positions
        if await revealUnregisteredIcons(of: Set(settled.compactMap(\.bundleIdentifier)), positions: positions) {
            positions = MenuBarAgentLayout.readPositions()
        }
        let newKeys = NewItemPlacement.newKeys(positions: positions, known: AgentKeyAliases.current().reading(Set(knownKeys)).union(reservedItemKeys), runningBundleIDs: running)
        guard !newKeys.isEmpty else {
            if !undoSpacerDrift() {
                positionsBeforeNewItems = positions
            }
            return
        }
        isReconciling = true
        preferences.knownMenuBarAgentKeys = Set(preferences.knownMenuBarAgentKeys ?? []).union(positions.keys).subtracting(reservedItemKeys).sorted()

        let newApps = Set(newKeys.compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:)))
        guard newApps.count <= NewItemPlacement.maxNewAppsPerPass else {
            log(.warning, "同时出现 \(newApps.count) 个新应用图标，疑似系统位置记录被重置，已保持原位")
            return
        }

        items = scanCurrentItems()
        let restored = NewItemPlacement.undoingDrift(in: positions, previous: previous)
        guard let order = orderWithItemsAtMarker(newKeys, positions: restored, anchors: anchors), let changed = writeMenuBarAgentOrder(order, positions: restored, saved: positions) else {
            log(.warning, "写入系统菜单栏位置失败，新应用图标保持原位")
            return
        }
        // These apps name their icons differently than reserved.
        releaseReservedItems(ofApps: Array(newApps))
        if changed > 0 {
            try? await Task.sleep(nanoseconds: Self.liveMoveDelay)
            items = scanCurrentItems()
            if !NewItemPlacement.isApplied(items: items, positions: MenuBarAgentLayout.readPositions(), isCollapsed: !isHiddenExpanded) {
                await restartMenuBarAgentToApplyLayout()
            }
        }
        log(.healed, "已放置新应用图标：\(newApps.sorted().joined(separator: "、"))")
        refreshItemsOnly()
    }

    /// Saved order after putting `keys` at the Layout Manager's marker, rightmost first.
    private func orderWithItemsAtMarker(_ keys: [String], positions: [String: Int], anchors: MenuBarAgentLayout.ZoneAnchors) -> [String]? {
        let agentKeys = Dictionary(
            items.compactMap { item in item.menuBarAgentKey.map { (item.identity.persistenceKey, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        let section = preferences.newItemsSection
        return NewItemPlacement.order(
            placing: keys,
            layout: liveSectionOrderMap()[section] ?? [],
            section: section,
            agentKeys: agentKeys,
            positions: positions,
            anchors: anchors
        )
    }

    private func observeRunningApps() {
        runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.new, .old]) { [weak self] _, change in
            let old = Set(change.oldValue ?? []), new = Set(change.newValue ?? [])
            let launched = new.subtracting(old).filter { $0.activationPolicy != .prohibited }.compactMap(\.bundleIdentifier)
            let quitApps = old.subtracting(new)
            let quit = quitApps.compactMap(\.bundleIdentifier)
            let launchedAgents = new.subtracting(old).filter { $0.activationPolicy == .accessory }
            Task { @MainActor [weak self] in
                self?.superviseAgentApps(launched: launchedAgents, quit: quitApps)
                self?.releaseReservedItems(ofApps: quit)
                for bundleID in launched where bundleID != Bundle.main.bundleIdentifier {
                    await self?.reserveMarkerPosition(for: bundleID)
                }
                if self?.isHostedMenuBar == true {
                    await self?.rescanHostedItems()
                }
            }
        }
    }

    /// macOS 14-26: checks on menu bar apps that start or quit. macOS 27 keeps their icons in place by itself.
    private func superviseAgentApps(launched: Set<NSRunningApplication>, quit: Set<NSRunningApplication>) {
        guard !isHostedMenuBar else { return }
        launched.filter { $0 != .current }.forEach(watchdog.appLaunched)
        quit.filter { $0.activationPolicy == .accessory }.forEach(watchdog.appTerminated)
    }

    /// macOS 27+: saves the marker's position for an app that never had an icon, before it creates one. The icon then
    /// appears there at once, however late the app creates it. Apps that name their icon differently are placed by
    /// `placeNewItemsIfNeeded` instead.
    private func reserveMarkerPosition(for bundleID: String) async {
        let deadline = Date().addingTimeInterval(Self.reservationTimeout)
        while isReconciling, Date() < deadline {
            try? await Task.sleep(nanoseconds: Self.reservationRetryDelay)
        }
        guard !isReconciling, hasPeekedOverflow, permissions.accessibilityGranted, isHostedMenuBar,
              let anchors = hostedSpacers?.anchors, let knownKeys = preferences.knownMenuBarAgentKeys else {
            return
        }
        let positions = MenuBarAgentLayout.readPositions()
        guard !positions.isEmpty,
              let key = NewItemPlacement.keyToReserve(bundleID: bundleID, positions: positions, known: AgentKeyAliases.current().reading(Set(knownKeys))),
              let order = orderWithItemsAtMarker([key], positions: positions, anchors: anchors),
              writeMenuBarAgentOrder(order, positions: positions) != nil else {
            return
        }
        reservedItemKeys.insert(key)
    }

    /// Turns reservations into known icons once the icon is on screen.
    private func confirmReservedItems() {
        guard !reservedItemKeys.isEmpty else { return }
        let reservedApps = Set(reservedItemKeys.compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:)))
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map(reservedApps.contains) == true }
        let visiblePIDs = Set(AccessibilityItems.readVisible(of: Set(apps.map(\.processIdentifier))).map(\.pid))
        let shown = Set(apps.filter { visiblePIDs.contains($0.processIdentifier) }.compactMap(\.bundleIdentifier))
        guard !shown.isEmpty else { return }

        let keys = reservedItemKeys.filter { MenuBarAgentLayout.bundleID(ofStatusKey: $0).map(shown.contains) == true }
        reservedItemKeys.subtract(keys)
        var updated = preferences
        updated.knownMenuBarAgentKeys = Set(updated.knownMenuBarAgentKeys ?? []).union(keys).sorted()
        updated.appsCheckedForNewItems = Set(updated.appsCheckedForNewItems).union(shown).sorted()
        preferences = updated
        log(.healed, "已放置新应用图标：\(shown.sorted().joined(separator: "、"))")
        refreshItemsOnly()
    }

    /// Deletes the reservations of apps that quit without showing an icon.
    private func releaseReservedItems(ofApps bundleIDs: [String]) {
        let keys = reservedItemKeys.filter { MenuBarAgentLayout.bundleID(ofStatusKey: $0).map(bundleIDs.contains) == true }
        guard !keys.isEmpty else { return }
        reservedItemKeys.subtract(keys)
        MenuBarAgentLayout.removePositions(keys)
    }

    /// macOS 27+: puts icons back that crossed the hidden spacer without being moved; see `NewItemPlacement.undoingSpacerDrift`.
    /// - Returns: False when there was nothing to undo.
    @discardableResult
    private func undoSpacerDrift() -> Bool {
        // The user is moving icons across the spacer on purpose.
        guard !isMenuBarDragActive, positionsBeforeDrag == nil,
              let previous = positionsBeforeNewItems, let anchors = hostedSpacers?.anchors else {
            return false
        }
        let saved = MenuBarAgentLayout.readPositions()
        guard let target = NewItemPlacement.undoingSpacerDrift(in: saved, previous: previous, anchors: anchors) else {
            return false
        }
        if writeMenuBarAgentOrder(target.order, positions: target.positions, saved: saved) == nil {
            log(.warning, "写入系统菜单栏位置失败，部分隐藏图标可能露在外面")
        } else {
            log(.healed, "系统重新编号了菜单栏图标，已把隐藏图标放回原分区")
        }
        Task { @MainActor [weak self] in await self?.rescanHostedItems() }
        return true
    }

    /// Rescans without blocking the main thread while the running apps are asked for their icons.
    private func rescanHostedItems() async {
        let ownPID = getpid()
        let entries = await Task.detached(priority: .userInitiated) {
            HostedMenuBarReader.readVisibleEntries(excluding: ownPID)
        }.value
        guard !isReconciling else { return }
        items = scanCurrentItems(hostedEntries: entries)
        syncDraftFromLive(force: false)
    }

    /// macOS 27+: a new app's icon is folded away while the Hidden zone is collapsed, and MenuBarAgent registers it
    /// only after the zone has opened and closed again. Does that once per app never seen before.
    /// - Parameters:
    ///   - apps: Bundle IDs of running apps that had time to create their status items.
    ///   - positions: Saved positions by plist key.
    /// - Returns: True when the zone was opened, so positions must be read again.
    private func revealUnregisteredIcons(of apps: Set<String>, positions: [String: Int]) async -> Bool {
        let due = apps.subtracting(preferences.appsCheckedForNewItems)
        // While the user has a zone open, wait: closing it for them would be intrusive.
        guard !due.isEmpty, !isHiddenExpanded, !isPopupBarVisible else { return false }

        let registered = Set(Set(positions.keys).subtracting(reservedItemKeys).compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:)))
        let needsReveal = !registered.isSuperset(of: due)
        preferences.appsCheckedForNewItems = Set(preferences.appsCheckedForNewItems).union(due).sorted()
        guard needsReveal else { return false }

        isReconciling = true
        statusBar.setExpanded(hidden: true, alwaysHidden: false)
        try? await Task.sleep(nanoseconds: Self.newItemRevealDelay)
        confirmReservedItems()
        statusBar.setExpanded(hidden: false, alwaysHidden: false)
        syncExpansionPublishedState()
        try? await Task.sleep(nanoseconds: Self.newItemRegistrationDelay)
        return true
    }

    /// macOS 27+: MenuBarAgent reads its saved positions only when it starts, so rewritten positions have no
    /// effect on the live bar until it restarts. Skipped when it was restarted moments ago.
    private func restartMenuBarAgentToApplyLayout(ignoringCooldown: Bool = false) async {
        if !ignoringCooldown, let last = lastMenuBarAgentRestart, Date().timeIntervalSince(last) < Self.menuBarAgentRestartCooldown {
            log(.warning, "系统菜单栏代理刚刚重启过，新布局将在下次重启代理后生效")
            return
        }
        lastMenuBarAgentRestart = Date()
        // The Layout Manager hides its Apply button while this text is set, so it must not outlive the restart.
        let previousProgressText = applyProgressText
        applyProgressText = t(.progressPreparing)
        let focusTask = keepWindowInFrontOnce()
        defer {
            focusTask?.cancel()
            applyProgressText = previousProgressText
        }
        if await HostedMenuBarReader.restartMenuBarAgent() {
            log(.info, "已重启系统菜单栏代理，新布局生效")
        } else {
            log(.warning, "重启系统菜单栏代理失败，新布局需要注销后重新登录才会生效")
        }
    }

    /// macOS activates another app while MenuBarAgent restarts, which puts BarTidy's window behind that app's.
    /// Brings the window back the first time that happens; later switches are the user's own.
    private func keepWindowInFrontOnce() -> Task<Void, Never>? {
        guard NSApp.isActive, let window = NSApp.keyWindow else { return nil }
        return Task {
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didResignActiveNotification).map({ _ in () }) {
                guard window.isVisible else { return }
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                return
            }
        }
    }

    /// Writes the positions that produce a right-to-left order; clock and Control Center keep theirs.
    /// - Parameters:
    ///   - order: Desired order, rightmost first.
    ///   - positions: Positions to plan from.
    ///   - saved: What MenuBarAgent has saved now, when that differs from `positions`.
    /// - Returns: Number of rewritten positions, or nil when the write did not stick.
    private func writeMenuBarAgentOrder(_ order: [String], positions: [String: Int], saved: [String: Int]? = nil) -> Int? {
        let order = MenuBarAgentLayout.order(order, placingFillSpacers: (hostedSpacers?.fillSpacerKeys ?? [:]))
        let fixed = Set(items.filter(\.isSystemImmovable).compactMap(\.menuBarAgentKey))
        let alternates = Dictionary(
            items.compactMap { item in item.menuBarAgentKey.map { ($0, item.alternateAgentKeys) } },
            uniquingKeysWith: { first, _ in first }
        )
        let planned = MenuBarAgentLayout.plannedPositions(for: MenuBarAgentLayout.order(order, keepingTogether: alternates, positions: positions).map {
            MenuBarAgentLayout.Slot(key: $0, position: positions[$0], isFixed: fixed.contains($0))
        })
        let target = positions.merging(planned) { _, new in new }
        let updates = target.filter { $0.value != (saved ?? positions)[$0.key] }
        guard MenuBarAgentLayout.writePositions(updates) else { return nil }
        positionsBeforeNewItems = MenuBarAgentLayout.readPositions()
        return updates.count
    }

    /// Makes sure a fill spacer has its place next to its zone spacer before it goes into the bar.
    private func saveFillSpacerPosition(besideSpacer spacerKey: String) -> Bool {
        let positions = MenuBarAgentLayout.readPositions()
        guard positions[spacerKey] != nil else { return false }
        let order = MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions)
        return MenuBarAgentLayout.order(order, placingFillSpacers: (hostedSpacers?.fillSpacerKeys ?? [:])) == order
            || writeMenuBarAgentOrder(order, positions: positions) != nil
    }

    // MARK: - Helpers

    /// Waits after an expand or collapse until the icons can be scanned.
    private func waitForSpacers(atLeast minimum: UInt64) async {
        try? await Task.sleep(nanoseconds: minimum)
        guard !isHostedMenuBar else { return }
        for _ in 0..<Self.spacerPollCount where !SectionClassifier.hasSettled(statusBar.currentGeometry()) {
            try? await Task.sleep(nanoseconds: Self.spacerPollInterval)
        }
    }

    /// Waits after a ⌘-drag until the other icons stopped making room. On macOS 15 they slide for about 0.3 s, and a drop
    /// point computed meanwhile can end up in the neighboring zone.
    private func waitForIconsToStop() async {
        var last = StatusWindowMover.windows()
        var stillChecks = 0
        for _ in 0..<Self.spacerPollCount where stillChecks < Self.stillCheckCount {
            try? await Task.sleep(nanoseconds: Self.spacerPollInterval)
            let now = StatusWindowMover.windows()
            stillChecks = now == last ? stillChecks + 1 : 0
            last = now
        }
    }

    /// Up to macOS 26: a planned move and the result of its ⌘-drag.
    private struct ZoneMove {
        let item: MenuBarItemSnapshot
        let section: MenuBarSection
        /// Icon to put this one left of; nil puts it beside the zone's spacer.
        var neighborID: CGWindowID?
        /// Nil when app menus cover the icon: a ⌘-drag would grab those menus.
        let dragOutcome: IconMoveOutcome?
    }

    /// Up to macOS 26: ⌘-drags an icon and waits until the menu bar is still again.
    private func drag(_ item: MenuBarItemSnapshot, to point: CGPoint, screenBounds: CGRect) async -> IconMoveOutcome {
        let mover = self.mover
        let outcome = await Task.detached(priority: .userInitiated) {
            mover.move(item: item, to: point, screenBounds: screenBounds)
        }.value
        await waitForIconsToStop()
        return outcome
    }

    /// Up to macOS 26: moves an icon through its window when the ⌘-drag did not bring it into its zone.
    ///
    /// Call with the zones closed. When open zones do not fit into the bar, app menus cover icons and drop points, and
    /// macOS 26 shows the icons in another order than the saved one, so only the closed zones tell where an icon is.
    private func finish(_ move: ZoneMove) async -> IconMoveOutcome {
        if let outcome = move.dragOutcome, outcome == .skippedUserInteracting { return outcome }
        let id = move.item.windowID
        let geometry = statusBar.currentGeometry()
        guard let frame = CGSBridge.shared.screenRect(for: id), SectionClassifier.isGeometryConsistent(geometry) else {
            return move.dragOutcome ?? .skippedOffscreen
        }
        if SectionClassifier.classify(itemFrame: frame, geometry: geometry) == move.section {
            if let outcome = move.dragOutcome { return outcome }
            if move.neighborID == nil { return .moved(newFrame: frame) }
        }
        let isPlaced = await iconRevealer.place(id, in: move.section, leftOf: move.neighborID)
        await waitForIconsToStop()
        let newFrame = CGSBridge.shared.screenRect(for: id) ?? frame
        return isPlaced ? .moved(newFrame: newFrame) : .failedDidNotMove(before: frame, after: newFrame)
    }

    /// Icons that can be ⌘-dragged now: dragging one covered by app menus would grab those menus.
    private func scanMovableItems() -> [MenuBarItemSnapshot] {
        scanCurrentItems().filter { !$0.isCoveredByMenus }
    }

    private func scanCurrentItems(hostedEntries: [AccessibilityItems.Entry]? = nil) -> [MenuBarItemSnapshot] {
        let geometry = statusBar.currentGeometry()
        guard isHostedMenuBar else {
            return windowScanner.scan(geometry: geometry, language: preferences.language, ownWindowIDs: zoneItems.windowIDs)
        }
        let scanned = hostedScanner.scan(
            entries: hostedEntries ?? HostedMenuBarReader.readVisibleEntries(excluding: getpid()),
            geometry: geometry,
            language: preferences.language,
            anchors: hostedSpacers?.anchors,
            gaps: preferences.gaps.compactMap { gap in
                hostedSpacers?.agentKey(of: gap).map {
                    HostedMenuBarScanner.Gap(gap: gap, agentKey: $0, frame: hostedSpacers?.frame(of: gap) ?? .zero)
                }
            }
        )
        // Accessibility keeps listing this icon after it was removed.
        return preferences.hidesProtectionIndicator
            ? scanned.filter { $0.identity.ownerKey != ProtectionIndicator.bundleID }
            : scanned
    }

    // MARK: - System & App Protection Override Indicator (macOS 27.3+)

    public func refreshProtectionIndicatorStyle() {
        protectionIndicatorStyle = ProtectionIndicator.style(
            hidesIcon: preferences.hidesProtectionIndicator,
            isPillAllowed: ProtectionIndicator.isPillAllowed()
        )
    }

    /// Applies the user's choice. Changing the icon may ask for access to Control Center's settings folder first.
    public func setProtectionIndicatorStyle(_ style: ProtectionIndicatorStyle) async {
        guard style != protectionIndicatorStyle, !isChangingProtectionIndicator else { return }
        isChangingProtectionIndicator = true
        defer {
            refreshProtectionIndicatorStyle()
            isChangingProtectionIndicator = false
            refreshItemsOnly()
        }
        if style != .pill {
            var canEdit = await Task.detached { ProtectionIndicator.canEditList() }.value
            if !canEdit, requestAccess(to: ProtectionIndicator.settingsFolder, message: t(.protectionAccessMessage)) {
                canEdit = await Task.detached { ProtectionIndicator.canEditList() }.value
            }
            guard canEdit else {
                log(.warning, "没有控制中心设置的访问权限，无法更改「系统与App保护覆盖」图标")
                return
            }
        }
        protectionIndicatorTask?.cancel()
        // A removal that is still running would hide the icon again.
        await protectionIndicatorTask?.value
        preferences.hidesProtectionIndicator = style == .hidden
        let isSaved = await Task.detached { () -> Bool in
            if style != .hidden { ProtectionIndicator.restoreIcon() }
            return ProtectionIndicator.setPillAllowed(style == .pill)
        }.value
        startProtectionIndicatorWatch()
        let title = style.localizedTitle(lang: .zhHans)
        log(isSaved ? .info : .warning, isSaved ? "「系统与App保护覆盖」已设为：\(title)" : "「系统与App保护覆盖」未能完全设为：\(title)")
    }

    /// Removes the icon whenever it is on screen. macOS brings it back after login, wake or a MenuBarAgent restart.
    private func startProtectionIndicatorWatch() {
        protectionIndicatorTask?.cancel()
        guard ProtectionIndicator.isSupported, preferences.hidesProtectionIndicator else { return }
        protectionIndicatorTask = Task { @MainActor [weak self] in
            var attempts = 0
            while !Task.isCancelled {
                guard let self else { return }
                var delay = Self.protectionIndicatorInterval
                if self.permissions.accessibilityGranted {
                    let isRemoved = await Task.detached(priority: .utility) { () -> Bool? in
                        guard HostedMenuBarReader.isIconDrawn(bundleID: ProtectionIndicator.bundleID) else { return nil }
                        return ProtectionIndicator.removeIcon()
                    }.value
                    attempts = isRemoved == nil ? 0 : attempts + 1
                    if isRemoved == true, attempts == 1 {
                        self.log(.healed, "已隐藏「系统与App保护覆盖」图标")
                    } else if isRemoved == false || attempts >= Self.protectionIndicatorMaxAttempts {
                        attempts = 0
                        self.log(.warning, "无法隐藏「系统与App保护覆盖」图标，1 分钟后重试")
                        delay = Self.protectionIndicatorRetryDelay
                    }
                }
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    // MARK: - ⌘-Dragging Icons in the Menu Bar

    /// Reveals every zone so the icon can be dropped into any of them.
    private func menuBarDragBegan() {
        // Our own moves are ⌘-drags too.
        guard !isReconciling else { return }
        undoSpacerDrift()
        let hidden = isHiddenExpanded || preferences.expandsWhileDragging
        let alwaysHidden = isAlwaysHiddenExpanded || (preferences.expandsWhileDragging && preferences.alwaysHiddenEnabled)
        guard hidden || alwaysHidden else { return }
        isMenuBarDragActive = true
        dragSettleTask?.cancel()
        autoCollapseTask?.cancel()
        if isPopupBarVisible {
            hidePopupBar()
        }
        rememberWindowsBeforeExpansion()
        if expansionBeforeDrag == nil {
            expansionBeforeDrag = (isHiddenExpanded, isAlwaysHiddenExpanded)
        }
        if positionsBeforeDrag == nil, isHostedMenuBar {
            positionsBeforeDrag = MenuBarAgentLayout.readPositions()
        }
        // The spacers must be there, or the side an icon is dropped on means nothing.
        statusBar.setExpanded(hidden: hidden, alwaysHidden: alwaysHidden, forMovingAnchor: true)
        syncExpansionPublishedState()
        startStrayTooltipSweep()
    }

    private func menuBarDragEnded() {
        guard isMenuBarDragActive else { return }
        isMenuBarDragActive = false
        dragSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.dragSettleDelay)
            guard let self, !Task.isCancelled else { return }
            self.iconRevealer.forgetIfMovedByUser()
            await self.returnRevealedIcon()
            if !self.isReconciling {
                self.saveManualMoves()
            }
            self.positionsBeforeDrag = nil
            if self.positionsBeforeNewItems != nil {
                // Icons the user just moved across the spacer are not drift.
                self.positionsBeforeNewItems = MenuBarAgentLayout.readPositions()
            }
            guard let before = self.expansionBeforeDrag else { return }
            if before.hidden {
                self.setExpansionState(hidden: true, alwaysHidden: before.alwaysHidden)
                self.scheduleAutoCollapseIfNeeded()
            } else {
                // Stays open for another drag while the cursor is on the bar, even with auto-collapse off.
                self.scheduleAutoCollapseIfNeeded(customDelay: Self.collapseDelayAfterDrag)
            }
        }
    }

    /// Makes the zone an icon was dropped in its rule.
    private func saveManualMoves() {
        let previous = Dictionary(items.map { ($0.identity.persistenceKey, $0.currentSection) }, uniquingKeysWith: { first, _ in first })
        let scanned = scanCurrentItems()
        // macOS 27 goes by the positions MenuBarAgent saves on every drop; a crowded bar folds the spacers themselves.
        let isReliable = isHostedMenuBar || SectionClassifier.isGeometryConsistent(statusBar.currentGeometry())
        let rules = isReliable ? ManualMoves.rules(items: scanned, previous: previous, preferences: preferences) : [:]
        if !rules.isEmpty {
            preferences.itemRules.merge(rules) { _, new in new }
            for item in scanned {
                if let section = rules[item.identity.persistenceKey] {
                    log(.info, "已记住手动移动：\(item.displayName) → \(section.displayTitle)")
                }
            }
        }
        restoreDriftedPositions(present: scanned)
        items = scanned
        syncDraftFromLive(force: false)
    }

    /// Keeps the icons of apps that are not running in their zones after a drop.
    private func restoreDriftedPositions(present: [MenuBarItemSnapshot]) {
        guard let previous = positionsBeforeDrag, let anchors = hostedSpacers?.anchors else { return }
        let positions = MenuBarAgentLayout.readPositions()
        let presentKeys = Set(present.compactMap(\.menuBarAgentKey) + present.flatMap(\.alternateAgentKeys) + [hostedSpacers?.toggleKey].compactMap { $0 })
        let moves = ManualMoves.drifted(previous: previous, current: positions, present: presentKeys, anchors: anchors)
        guard !moves.isEmpty else { return }
        let order = MenuBarAgentLayout.order(
            moving: moves, in: MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions), anchors: anchors
        )
        if order.flatMap({ writeMenuBarAgentOrder($0, positions: positions) }) == nil {
            log(.warning, "写入系统菜单栏位置失败，\(moves.count) 个未运行应用的图标可能换了分区")
        }
    }

    private func setExpansionState(hidden: Bool, alwaysHidden: Bool) {
        expansionBeforeDrag = nil
        if hidden || alwaysHidden {
            rememberWindowsBeforeExpansion()
        }
        statusBar.setExpanded(hidden: hidden, alwaysHidden: alwaysHidden)
        syncExpansionPublishedState()
        if hidden || alwaysHidden {
            // « appears now. An idle sweep could sleep through a quick touch and collapse.
            startStrayTooltipSweep()
        }
    }

    private func syncExpansionPublishedState() {
        isHiddenExpanded = statusBar.isHiddenExpanded
        isAlwaysHiddenExpanded = statusBar.isAlwaysHiddenExpanded
    }

    private func scheduleAutoCollapseIfNeeded(customDelay: Double? = nil) {
        autoCollapseTask?.cancel()
        let seconds = customDelay ?? preferences.autoCollapseSeconds
        guard seconds > 0, (isHiddenExpanded || isAlwaysHiddenExpanded) else { return }

        autoCollapseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            while !Task.isCancelled {
                guard let self, (self.isHiddenExpanded || self.isAlwaysHiddenExpanded) else { return }
                // Collapsing takes the icon away, which closes the menu or popover the user is still looking at.
                let isInUse = { Self.isCursorNearMenuBar() || self.isStatusItemPopupOpen() }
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

    private func rememberWindowsBeforeExpansion() {
        // Going from Hidden to Always Hidden must not write off a popup that is already open.
        guard !isHiddenExpanded, !isAlwaysHiddenExpanded else { return }
        windowsBeforeExpansion = Set(StatusItemPopups.onscreenWindows().map(\.windowNumber))
    }

    private func isStatusItemPopupOpen() -> Bool {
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
    private func statusItemOwners(among pids: Set<pid_t>) -> Set<pid_t> {
        // By bundle ID as well: `items` keeps the old PID of an app that relaunched while its icon is folded.
        let iconApps = Set((preferences.knownMenuBarAgentKeys ?? []).compactMap(MenuBarAgentLayout.bundleID(ofStatusKey:)))
        let itemPIDs = Set(items.map(\.pid))
        return pids.filter { pid in
            pid != getpid() && (itemPIDs.contains(pid)
                || NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.map(iconApps.contains) == true)
        }
    }

    /// Keeps closing tooltips that macOS 27 opens for the wrong status item (see `StrayTooltipSweeper`).
    /// The hosted check runs per sweep because the toggle's window may not be hosted yet right after setup.
    private func startStrayTooltipSweep() {
        let idleInterval = Double(Self.strayTooltipIdleInterval) / 1_000_000_000
        strayTooltipTask?.cancel()
        strayTooltipTask = Task { @MainActor [weak self] in
            var lastSweep = Date.distantPast
            var lastNear = Date.distantPast
            while !Task.isCancelled {
                guard let self else { return }
                if Self.isCursorNearMenuBar() {
                    lastNear = Date()
                }
                let mayOpenTooltip = Date().timeIntervalSince(lastNear) < Self.strayTooltipFollowUp || self.overflowTouch.isPending(now: Date())
                let isFast = mayOpenTooltip || self.isHiddenExpanded || self.overflowTouch.isStackShown
                try? await Task.sleep(nanoseconds: isFast ? Self.strayTooltipFastInterval : Self.strayTooltipIdleInterval)
                if isFast {
                    await self.preventOverflowTooltips()
                }
                if mayOpenTooltip || Date().timeIntervalSince(lastSweep) >= idleInterval {
                    lastSweep = Date()
                    self.sweepStrayTooltips()
                }
            }
        }
    }

    /// Cancels the tooltips of icons stacked under « before they open, once the cursor has touched that spot.
    private func preventOverflowTooltips() async {
        guard isHostedMenuBar, permissions.accessibilityGranted, let cursor = CursorGuard.currentCursorLocation() else {
            return
        }
        if Date().timeIntervalSince(overflowStackReadDate) >= Self.overflowStackMaxAge {
            overflowStackReadDate = Date()
            let stack = await Task.detached(priority: .userInitiated) { HostedMenuBarReader.readOverflowStack() }.value
            overflowTouch.update(stack: stack)
        }
        let now = Date()
        overflowTouch.track(cursor: cursor, isExpanded: isHiddenExpanded || isAlwaysHiddenExpanded, now: now)
        let pids = overflowTouch.takePIDsToCancel(now: now)
        guard !pids.isEmpty else { return }
        // A posted click could close an app's open menu or popover.
        for pid in pids.subtracting(StrayTooltipSweeper.windowOwners()) {
            StrayTooltipSweeper.dismiss(pid: pid)
        }
    }

    private func sweepStrayTooltips() {
        guard isHostedMenuBar else {
            return
        }
        let tooltips = StrayTooltipSweeper.onscreenTooltips()
        let openWindows = Set(tooltips.map(\.windowNumber))
        strayTooltipDismissals = strayTooltipDismissals.filter { openWindows.contains($0.key) }
        guard !tooltips.isEmpty, permissions.accessibilityGranted else {
            return
        }
        let owners = statusItemOwners(among: Set(tooltips.map(\.pid)))
        let now = Date()
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // Cheap pass first: only read the owners' icons through Accessibility when a tooltip could be stray.
        let cursor = CursorGuard.currentCursorLocation()
        let windowOwners = StrayTooltipSweeper.windowOwners()
        let candidates = StrayTooltipSweeper.strays(in: tooltips, statusItemOwners: owners, visibleItemFrames: [:], frontmostPID: frontmost, cursor: cursor, windowOwners: windowOwners)
            .filter { StrayTooltipSweeper.needsDismissal(lastDismissal: strayTooltipDismissals[$0.windowNumber], now: now) }
        guard !candidates.isEmpty else {
            return
        }
        let visible = Dictionary(grouping: AccessibilityItems.readVisible(of: Set(candidates.map(\.pid))), by: \.pid)
            .mapValues { $0.map(\.frame) }
        for stray in StrayTooltipSweeper.strays(in: candidates, statusItemOwners: owners, visibleItemFrames: visible, frontmostPID: frontmost, cursor: cursor, windowOwners: windowOwners) {
            StrayTooltipSweeper.dismiss(pid: stray.pid)
            strayTooltipDismissals[stray.windowNumber] = now
            let name = NSRunningApplication(processIdentifier: stray.pid)?.localizedName ?? "\(stray.pid)"
            log(.info, "已关闭 \(name) 被系统错误弹出的菜单栏提示框")
        }
    }

    /// True when the cursor is within the top band of whichever display it is on (any display can host a menu bar).
    private static func isCursorNearMenuBar() -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else {
            return false
        }
        return mouse.y >= screen.frame.maxY - menuBarHoverBand
    }

    public func log(_ level: DiagnosticEvent.Level, _ message: String) {
        diagnosticLogs.insert(DiagnosticEvent(level: level, message: message), at: 0)
        if diagnosticLogs.count > 80 {
            diagnosticLogs.removeLast(diagnosticLogs.count - 80)
        }
    }

    private func presentContextMenu(from button: NSStatusBarButton, onOpenSettings: @escaping () -> Void) {
        let menu = NSMenu()

        let rescueItem = NSMenuItem(
            title: t(.ctxRescue),
            action: #selector(ContextMenuProxy.rescueNow),
            keyEquivalent: "r"
        )
        let settingsItem = NSMenuItem(
            title: t(.ctxOpenSettings),
            action: #selector(ContextMenuProxy.openSettings),
            keyEquivalent: ","
        )
        let updateTitle: String = {
            if case .available(let release) = updateState {
                return tf(.ctxUpdateAvailableFormat, release.version.description)
            }
            return t(.ctxCheckForUpdates)
        }()
        let updateItem = NSMenuItem(
            title: updateTitle,
            action: #selector(ContextMenuProxy.checkUpdates),
            keyEquivalent: "u"
        )
        let quitItem = NSMenuItem(
            title: t(.ctxQuit),
            action: #selector(ContextMenuProxy.quitApp),
            keyEquivalent: "q"
        )

        let proxy = ContextMenuProxy(appState: self, onOpenSettings: onOpenSettings)
        for item in [rescueItem, settingsItem, updateItem, quitItem] {
            item.target = proxy
        }
        objc_setAssociatedObject(menu, "BarTidyMenuProxy", proxy, .OBJC_ASSOCIATION_RETAIN)

        menu.addItem(rescueItem)
        menu.addItem(settingsItem)
        menu.addItem(updateItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)

        guard let window = button.window else { return }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        let barBottom = min(frame.minY, window.screen?.visibleFrame.maxY ?? frame.minY)
        menu.popUp(positioning: nil, at: NSPoint(x: frame.minX, y: barBottom - Self.contextMenuGap), in: nil)
    }
}

@MainActor
private final class ContextMenuProxy: NSObject {
    weak var appState: AppState?
    let onOpenSettings: () -> Void

    init(appState: AppState, onOpenSettings: @escaping () -> Void) {
        self.appState = appState
        self.onOpenSettings = onOpenSettings
    }

    @objc func rescueNow() {
        guard let state = appState else { return }
        Task { @MainActor in
            await state.rescueAllIconsNow()
        }
    }

    @objc func openSettings() {
        onOpenSettings()
    }

    @objc func checkUpdates() {
        guard let state = appState else { return }
        Task { @MainActor in
            await state.checkForUpdates(interactive: true)
        }
    }

    @objc func quitApp() {
        NSApp.terminate(nil)
    }
}
