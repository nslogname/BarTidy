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

    private let zoneItems = ZoneItems()
    /// 当前系统的菜单栏实现。只创建这一个，另一个系统的代码不会运行，也不占内存。
    private lazy var backend: any MenuBarBackend = switch MenuBarSystem.current {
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

    /// Distance (pt) from the menu bar to the first item of the right-click menu. AppKit draws 5pt of menu above that
    /// item, and a menu that touches the bar has its first item folded away.
    private static let contextMenuGap: CGFloat = 6

    private let preferencesStore = PreferencesStore()
    let reconciler = ReconcilerEngine()

    /// Reports `LSUIElement` apps too, unlike NSWorkspace's launch notification.
    private var runningAppsObservation: NSKeyValueObservation?

    private let clickForwarder = ClickForwarder()
    private lazy var captureEngine = IconCaptureEngine(capturer: backend.iconCapturer)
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

    private(set) var isMenuBarDragActive = false

    /// Zones open before a ⌘-drag revealed them all; nil once the user or auto-collapse changed them again.
    private var expansionBeforeDrag: (hidden: Bool, alwaysHidden: Bool)?

    private var dragSettleTask: Task<Void, Never>?

    /// Time the bar needs to lay out a dropped icon.
    private static let dragSettleDelay: UInt64 = 400_000_000

    private static let collapseDelayAfterDrag: Double = 1.5

    /// Windows on screen when the zones last expanded; only popups opened since then hold back auto-collapse.
    private var windowsBeforeExpansion: Set<CGWindowID> = []

    @Published public private(set) var protectionIndicatorStyle: ProtectionIndicatorStyle = .icon

    @Published public private(set) var isChangingProtectionIndicator = false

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
        dragMonitor.stop()
        runningAppsObservation = nil
        backend.stop()
        watchdog.stop()
        popupPanel?.hidePanel()
        returnIconTask?.cancel()
        backend.revealer.putBackBeforeQuitting()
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

    /// Asks for access to the saved icon positions, then arranges the icons.
    public func requestLayoutAccess() async {
        guard backend.requestLayoutAccess() else { return }
        await followPermissionGrants()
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
        return backend.leftToRight(matching, settledKeys: settledKeys)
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
        guard force || backend.revealer.revealedItem == nil else { return }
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

    func liveSectionOrderMap() -> [MenuBarSection: [String]] {
        var map: [MenuBarSection: [String]] = [.shown: [], .hidden: [], .alwaysHidden: []]
        for sec in MenuBarSection.allCases {
            map[sec] = orderedItems(in: sec).map { $0.identity.persistenceKey }
        }
        return backend.addingMarker(to: map)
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

    var spacingSkipsSystemIcons: Bool { backend.spacingSkipsSystemIcons }

    /// Nil when this macOS has no gaps between icons.
    var gapEditor: (any GapEditing)? { backend.gapEditor }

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
                items: items, draftShown: draftOrder[.shown] ?? [], toggleFrame: backend.spacers.toggleSlotFrame, leadingEdge: edge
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

        await backend.applyDraft()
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
            popupRefreshTask = Task { @MainActor [weak self] in await self?.refreshPopupIcons() }
        }
    }

    func captureIcons(of items: [MenuBarItemSnapshot]) async {
        for (key, icon) in await captureEngine.captureIcons(for: items) {
            itemIcons[key] = icon
        }
        if captureEngine.hasTimedOut {
            log(.warning, "系统截图服务没有响应，图标预览改用已保存的图标或应用图标")
        }
    }

    private func refreshPopupIcons() async {
        await backend.refreshPopupIcons(orderedItems(in: .hidden) + (popupShowsAlwaysHidden ? orderedItems(in: .alwaysHidden) : []))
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

        let target = await backend.prepareClick(on: item)
        await forwardClick(clickType, to: target)

        if preferences.collapseAfterPopupClick {
            scheduleAutoCollapseIfNeeded(customDelay: Self.collapseDelayAfterPopupClick)
        }
    }

    private func forwardClick(_ clickType: ForwardedClickType, to target: MenuBarItemSnapshot) async {
        let forwarderRef = self.clickForwarder
        let bounds = statusBar.currentGeometry().screenBounds
        let liveFrame = backend.liveFrame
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
        guard !isReconciling, !isHiddenExpanded, !isAlwaysHiddenExpanded, !item.isSystemImmovable,
              backend.canReveal(item) else { return false }
        isReconciling = true
        defer { isReconciling = false }
        let hasRoom = ShownZoneRoom.hiddenZoneFits(
            items: items.filter { $0.currentSection == .shown || $0.id == item.id },
            toggleFrame: backend.spacers.toggleSlotFrame,
            hiddenSpacerFrame: backend.spacers.hiddenSpacerWindowFrame,
            spacerWidth: 0,
            leadingEdge: backend.spacers.leadingEdge ?? 0,
            zones: [item.currentSection]
        )
        let isRevealed = await backend.revealer.reveal(item, besideToggle: !hasRoom)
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
                guard let self, let item = self.backend.revealer.revealedItem else { return }
                if !self.isReconciling, !Self.isOwnerFrontmost(of: item), self.isMenuBarIdle {
                    await self.recaptureVisibleIcons { $0.identity == item.identity }
                    guard !Task.isCancelled, self.backend.revealer.revealedItem?.id == item.id else { return }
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
        await captureIcons(of: backend.scan().filter { !$0.isOffscreen && isIncluded($0) })
    }

    /// Whether moving an icon now would not get in the way of the user.
    private var isMenuBarIdle: Bool {
        // With a context menu of the Layout Manager open, updating the tiles would void the choice made in it.
        NSEvent.pressedMouseButtons == 0 && !isCursorNearMenuBar && RunLoop.main.currentMode != .eventTracking
            && !isStatusItemPopupOpen()
    }

    /// Puts back icons that stayed in the bar after a click in the Popup Bar, mostly because their app quit and is running again.
    /// - Returns: Whether an icon moved.
    private func returnStrayIcons(_ items: [MenuBarItemSnapshot]) async -> Bool {
        guard permissions.accessibilityGranted, isMenuBarIdle else { return false }
        let returned = await backend.revealer.returnStrays(items)
        returned.forEach { log(.info, "\($0.displayName) 已放回原分区") }
        return !returned.isEmpty
    }

    /// Puts the icon from the last Popup Bar click back into its hidden zone.
    private func returnRevealedIcon() async {
        if putBackTask == nil, !isReconciling, let item = backend.revealer.revealedItem {
            isReconciling = true
            // A task of its own, so that canceling the caller does not cut it short.
            putBackTask = Task { await putBack(item) }
        }
        await putBackTask?.value
    }

    private func putBack(_ item: MenuBarItemSnapshot) async {
        defer { (isReconciling, putBackTask) = (false, nil) }
        if await !backend.revealer.putBack() {
            log(.warning, "\(item.displayName) 未能放回原分区")
        }
        if items.first(where: { $0.id == item.id })?.currentSection != item.currentSection {
            refreshItemsOnly()
        }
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
    func performPreviewRefresh() async {
        let prevHidden = isHiddenExpanded
        let prevAlways = isAlwaysHiddenExpanded

        statusBar.setExpanded(hidden: true, alwaysHidden: preferences.alwaysHiddenEnabled)
        await backend.showAllForPreview()

        let scanned = backend.scan()
        self.items = scanned
        await captureIcons(of: scanned)

        backend.endPreview()
        statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
        syncExpansionPublishedState()
        await backend.waitForSpacers(atLeast: 120_000_000)
        self.items = backend.scan()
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
        self.items = backend.scan()
        for item in items where itemIcons[item.identity.persistenceKey] == nil {
            itemIcons[item.identity.persistenceKey] = captureEngine.cachedIcon(for: item) ?? captureEngine.fallbackIcon(for: item)
        }
        syncDraftFromLive(force: false)
    }

    // MARK: - Self-Healing Reconciler Loop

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
        var initialItems = backend.scan()
        if rescueOnly, await returnStrayIcons(initialItems) {
            initialItems = backend.scan()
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

        await backend.carryOut(plan, trigger: trigger, rescueOnly: rescueOnly, capturesPreviews: forceCapturePreviews)
    }

    /// Whether the Layout Manager still needs one full scan to list every icon.
    public var needsFullScan: Bool { backend.needsFullScan }

    private func observeRunningApps() {
        runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.new, .old]) { [weak self] _, change in
            let change = RunningAppsChange(old: Set(change.oldValue ?? []), new: Set(change.newValue ?? []))
            Task { @MainActor [weak self] in
                await self?.backend.appsChanged(change)
            }
        }
    }

    // MARK: - System & App Protection Override Indicator (macOS 27.3+)

    var hasProtectionIndicator: Bool { backend.protectionIndicator != nil }

    public func refreshProtectionIndicatorStyle() {
        if let style = backend.protectionIndicator?.style {
            protectionIndicatorStyle = style
        }
    }

    public func setProtectionIndicatorStyle(_ style: ProtectionIndicatorStyle) async {
        guard let indicator = backend.protectionIndicator, style != protectionIndicatorStyle, !isChangingProtectionIndicator else { return }
        isChangingProtectionIndicator = true
        await indicator.change(to: style)
        refreshProtectionIndicatorStyle()
        isChangingProtectionIndicator = false
        refreshItemsOnly()
    }

    // MARK: - ⌘-Dragging Icons in the Menu Bar

    /// Reveals every zone so the icon can be dropped into any of them.
    private func menuBarDragBegan() {
        // Our own moves are ⌘-drags too.
        guard !isReconciling else { return }
        let hidden = isHiddenExpanded || preferences.expandsWhileDragging
        let alwaysHidden = isAlwaysHiddenExpanded || (preferences.expandsWhileDragging && preferences.alwaysHiddenEnabled)
        backend.dragBegan(opensZones: hidden || alwaysHidden)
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
        // The spacers must be there, or the side an icon is dropped on means nothing.
        statusBar.setExpanded(hidden: hidden, alwaysHidden: alwaysHidden, forMovingAnchor: true)
        syncExpansionPublishedState()
        backend.zonesOpened()
    }

    private func menuBarDragEnded() {
        guard isMenuBarDragActive else { return }
        isMenuBarDragActive = false
        dragSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.dragSettleDelay)
            guard let self, !Task.isCancelled else { return }
            self.backend.revealer.forgetIfMovedByUser()
            await self.returnRevealedIcon()
            if !self.isReconciling {
                self.saveManualMoves()
            }
            self.backend.dragEnded()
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
        let scanned = backend.scan()
        let rules = backend.tellsZonesReliably ? ManualMoves.rules(items: scanned, previous: previous, preferences: preferences) : [:]
        if !rules.isEmpty {
            preferences.itemRules.merge(rules) { _, new in new }
            for item in scanned {
                if let section = rules[item.identity.persistenceKey] {
                    log(.info, "已记住手动移动：\(item.displayName) → \(section.displayTitle)")
                }
            }
        }
        backend.dropSaved(present: scanned)
        items = scanned
        syncDraftFromLive(force: false)
    }

    private func setExpansionState(hidden: Bool, alwaysHidden: Bool) {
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

    private func scheduleAutoCollapseIfNeeded(customDelay: Double? = nil) {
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

    private func rememberWindowsBeforeExpansion() {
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
