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
            if oldValue.language != preferences.language {
                statusBar.updateAccessibility(language: preferences.language)
                onLanguageChanged?(preferences.language)
                refreshItemsOnly()
            }
            if oldValue.collapseAfterPopupClick != preferences.collapseAfterPopupClick,
               preferences.collapseAfterPopupClick {
                Task { @MainActor [weak self] in
                    await self?.collapseManualRevealIfNeeded()
                }
            }
            if oldValue.watchedItemKeys != preferences.watchedItemKeys
                || oldValue.iconWatchShowMode != preferences.iconWatchShowMode
                || oldValue.iconWatchDurationSeconds != preferences.iconWatchDurationSeconds {
                if preferences.iconWatchShowMode == .always {
                    iconWatchSuppressedUntilMatch.removeAll()
                }
                iconWatchSuppressedUntilMatch.formIntersection(preferences.watchedItemKeys)
                for key in oldValue.watchedItemKeys where !preferences.watchedItemKeys.contains(key) {
                    dockBadgeWatch.reset(key)
                }
                iconWatchPendingMismatch.formIntersection(preferences.watchedItemKeys)
                Task { @MainActor [weak self] in
                    await self?.evaluateIconWatches()
                }
            }
        }
    }

    @Published public var items: [MenuBarItemSnapshot] = [] {
        didSet {
            scanRevision &+= 1
            popupPanel?.resizeIfVisible()
        }
    }
    private var scanRevision: UInt64 = 0
    private var pendingRefresh: Task<Void, Never>?
    private var hoverOpenedAt: TimeInterval?
    @Published public var itemIcons: [String: CapturedMenuItemIcon] = [:]
    @Published public var permissions: PermissionManager.Status = PermissionManager.currentStatus()
    @Published public var isHiddenExpanded: Bool = false
    @Published public var isAlwaysHiddenExpanded: Bool = false
    @Published public var isPopupBarVisible: Bool = false {
        didSet { statusBar.setPopupBarShown(isPopupBarVisible) }
    }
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
        case upToDate(latest: String)
        case available(ReleaseInfo)
        case error(String)
    }

    /// Marketing version used for update comparison (CFBundleShortVersionString only).
    public var currentVersionString: String {
        UpdateChecker.currentAppVersion
    }

    /// Version shown in every UI surface, combining version and build from the running bundle's Info.plist.
    public var currentVersionDisplay: String {
        UpdateChecker.currentAppVersionDisplay
    }

    public var releasesPageURL: URL {
        updateChecker.releasesPageURL
    }

    public let statusBar = StatusBarController()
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
    private let scanner = MenuBarScanner()
    private let reconciler = ReconcilerEngine()

    /// macOS 27+: whether one full scan (zones expanded, « opened) has listed every item since launch.
    private var hasPeekedOverflow = false

    private var lastMenuBarAgentRestart: Date?

    /// Time for the « overflow to lay out its items after opening.
    private static let overflowPeekDelay: UInt64 = 600_000_000

    /// Limit restarts to explicit layout applies, never temporary reveals or watch updates.
    private static let menuBarAgentRestartCooldown: TimeInterval = 8
    private let mover = IconMover()
    private let clickForwarder = ClickForwarder()
    private let captureEngine = IconCaptureEngine()
    private let updateChecker = UpdateChecker()
    private let updateWindowController = UpdateWindowController()

    private var isLoadingPreferences = false
    private var autoCollapseTask: Task<Void, Never>?
    private var iconWatchTask: Task<Void, Never>?
    private var iconWatchSessions: [String: IconWatchRevealSession] = [:]
    private var pendingWatchRestores: [String: IconWatchRevealSession] = [:]
    private let iconWatchBaselines = IconWatchBaselineStore()
    private var revealedWatchKeys: Set<String> { popupReveal.protectedKeys(watches: Set(iconWatchSessions.keys)) }
    /// Hidden items left on the main bar because Popup clicks are not set to collapse again.
    private var popupReveal = PopupReveal()
    private var originalPopupOrder: [String] = []
    private var menuInteraction: MenuInteraction?
    private var menuCloseTask: Task<Void, Never>?
    private var forceManualRestore = false

    private var trackingMenu: Bool {
        guard let pid = menuInteraction?.pid else { return false }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        let visible = windows?.contains { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let level = info[kCGWindowLayer as String] as? Int else { return false }
            if level == Int(CGWindowLevelForKey(.popUpMenuWindow)) { return true }
            guard level == Int(CGWindowLevelForKey(.statusWindow)),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
            return frame.height > 48
        }
        return menuInteraction?.isActive(menuVisible: visible, now: ProcessInfo.processInfo.systemUptime) == true
    }

    private func trackForwardedMenu(_ item: MenuBarItemSnapshot) {
        menuCloseTask?.cancel()
        menuInteraction = MenuInteraction(pid: item.pid, key: item.id, slot: item.processItemIndex,
                                          now: ProcessInfo.processInfo.systemUptime)
        refreshMenuReplicas()
        menuCloseTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
                guard let self, self.menuInteraction?.key == item.id else { return }
                if self.trackingMenu || self.isForwardingPopupClick || self.isReconciling { continue }
                if self.forceManualRestore || self.preferences.collapseAfterPopupClick {
                    await self.collapseManualRevealIfNeeded(force: self.forceManualRestore)
                    if self.popupReveal.key == item.id { continue }
                }
                if self.popupReveal.key == nil { self.menuInteraction = nil }
                return
            }
        }
    }

    private func refreshMenuReplicas() {
        guard let current = menuInteraction else { return }
        let latest = HostedMenuBarReader.frames(forPID: current.pid, itemIndex: current.slot,
                                               slots: HostedMenuBarReader.readHostedSlots()).map(\.frame)
        menuInteraction?.refreshReplicas(latest, screens: DisplayGeometry.currentScreenBoundsCG(),
                                         now: ProcessInfo.processInfo.systemUptime)
    }

    /// Launch time used to keep hidden-item watch probes from flashing icons during startup settle.
    private let launchedAt = Date()
    /// Timed reveals that already ran for the current mismatch; cleared after the icon matches again.
    private var iconWatchSuppressedUntilMatch: Set<String> = []
    /// Watched items whose last usable sample differed from the baseline; a second mismatch confirms the reveal.
    private var iconWatchPendingMismatch: Set<String> = []
    private var dockBadgeWatch = DockBadgeWatch()
    /// Hidden watched items temporarily shown so a live glyph can be captured, keyed by persistence key.
    private var iconWatchProbeRestore: [String: MenuBarSection] = [:]
    private var isEvaluatingIconWatches = false
    /// True while a Popup Bar click is being forwarded, so watch sampling cannot expand or recrop mid-click.
    private var isForwardingPopupClick = false
    /// How often watched glyphs are recaptured and compared with their baselines.
    private static let iconWatchInterval: UInt64 = 2_500_000_000

    private var strayTooltipTask: Task<Void, Never>?

    /// Stray tooltip windows already dismissed and still fading out, so each one is clicked away only once.
    private var dismissedStrayTooltips: Set<CGWindowID> = []

    /// Misrouted tooltips open about 1s after the cursor stops on «, so sweep often while it is near the bar.
    private static let strayTooltipFastInterval: UInt64 = 400_000_000

    private static let strayTooltipIdleInterval: UInt64 = 2_000_000_000

    private var popupPanel: PopupBarPanel?
    private var popupTriggerScreenBounds: CGRect?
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
            language: preferences.language
        )

        statusBar.onMenuBarMouseDown = { [weak self] point in
            guard let self, self.menuInteraction != nil,
                  DisplayGeometry.currentScreenBoundsCG().contains(where: {
                      $0.contains(point) && point.y - $0.minY < 64
                  }) else { return }
            self.menuInteraction?.clicked(at: point, now: ProcessInfo.processInfo.systemUptime)
        }
        statusBar.onToggleClick = { [weak self] includeAlwaysHidden, clickAppKit in
            guard let self else { return }
            // Popup toggles are synchronous. A later Task can run after the cursor has moved
            // and after icon capture has occupied the main actor.
            if !includeAlwaysHidden, self.preferences.expandMode == .popupBar {
                let changed = self.popupTriggerScreenChanged(clickAt: clickAppKit)
                let justHovered = self.hoverOpenedAt.map { ProcessInfo.processInfo.systemUptime - $0 < 0.35 } ?? false
                self.hoverOpenedAt = nil
                if self.isPopupBarVisible {
                    if changed {
                        self.showPopupBarInstant(clickAt: clickAppKit)
                    } else if !justHovered {
                        self.hidePopupBar()
                    }
                } else {
                    self.showPopupBarInstant(clickAt: clickAppKit)
                }
                return
            }
            Task { @MainActor in
                await self.handleToggleAction(includeAlwaysHidden: includeAlwaysHidden, clickAt: clickAppKit)
            }
        }

        statusBar.onHoverEnter = { [weak self] clickAppKit in
            guard let self, !self.isHiddenExpanded, !self.isForwardingPopupClick, !self.trackingMenu else { return false }
            if self.preferences.expandMode == .popupBar {
                if self.isPopupBarVisible {
                    if self.popupTriggerScreenChanged(clickAt: clickAppKit) {
                        self.showPopupBarInstant(clickAt: clickAppKit)
                        self.hoverOpenedAt = ProcessInfo.processInfo.systemUptime
                    }
                    return true
                }
                self.showPopupBarInstant(clickAt: clickAppKit)
                self.hoverOpenedAt = ProcessInfo.processInfo.systemUptime
                return true
            }
            guard !self.isReconciling else { return false }
            Task { @MainActor [weak self] in
                guard let self, !self.isHiddenExpanded, !self.isReconciling else { return }
                await self.handleToggleAction(includeAlwaysHidden: false, clickAt: clickAppKit)
            }
            return true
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
                await self?.reapplyHostedZoneRulesAfterSpacerSettle(trigger: reason)
            }
        }

        watchdog.onPeriodicTick = { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshPermissions()
                await self?.collapseManualRevealIfNeeded()
                await self?.reapplyHostedZoneRulesAfterSpacerSettle(trigger: "周期复位")
            }
        }

        watchdog.start()
        startStrayTooltipSweep()
        startIconWatchLoop()

        ensureHostedZoneAnchors()
        Task { @MainActor in
            await self.reapplyHostedZoneRulesAfterSpacerSettle(trigger: "启动后复位")
            try? await Task.sleep(nanoseconds: 600_000_000)
            self.ensureHostedZoneAnchors()
            await self.reapplyHostedZoneRulesAfterSpacerSettle(trigger: "启动后复位")
            await self.reconcileAndRefresh(trigger: "启动对齐", quietIfClean: true, forceCapturePreviews: false, rescueOnly: false)
            await self.reapplyHostedZoneRulesAfterSpacerSettle(trigger: "启动后复位")
            await self.captureHostedPreviewsWithoutExpand()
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
        strayTooltipTask?.cancel()
        menuCloseTask?.cancel()
        iconWatchTask?.cancel()
        watchdog.stop()
        popupPanel?.hidePanel()
        updateWindowController.close()
        statusBar.resetAllSpacersForTermination()
    }

    public func refreshPermissions() {
        permissions = PermissionManager.currentStatus()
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

    // MARK: - Software Updates

    public func checkForUpdates(interactive: Bool) async {
        if case .checking = updateState { return }
        updateState = .checking
        let checker = self.updateChecker
        let current = currentVersionString
        let result = await checker.checkLatest(currentVersion: current)

        switch result {
        case .upToDate(_, let latest):
            updateState = .upToDate(latest: latest.description)
            log(.info, "检查更新：已是最新版本（当前 v\(currentVersionDisplay)，远端 v\(latest.description)）")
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
        if statusBar.isHostedMenuBar() {
            if section == .hidden, let saved = preferences.sectionOrder[section.rawValue] {
                return LayoutDiffPlanner.savedOrder(Array(matching.reversed()), keys: saved) {
                    $0.identity.persistenceKey
                }
            }
            // Hosted scans come ordered right to left by MenuBarAgent's saved positions; folded items only
            // carry the frame they were last seen at, so their frames cannot order them.
            return matching.reversed()
        }
        return matching.sorted { lhs, rhs in
            if lhs.frame.minX != rhs.frame.minX {
                return lhs.frame.minX < rhs.frame.minX
            }
            return lhs.windowID < rhs.windowID
        }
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

    public func syncDraftFromLive(force: Bool = false) {
        if hasPendingDraftChanges && !force {
            let liveKeys = Set(items.map { $0.identity.persistenceKey })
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
        var temporary = iconWatchProbeRestore
        for session in Array(iconWatchSessions.values) + Array(pendingWatchRestores.values) {
            temporary[session.itemKey] = session.previousSection
        }
        if let key = popupReveal.key { temporary[key] = .hidden }
        for item in items where temporary[item.id] != nil {
            let zone = preferences.explicitRule(for: item.identity) ?? temporary[item.id]
            temporary[item.id] = zone == .alwaysHidden && !preferences.alwaysHiddenEnabled ? .hidden : zone
        }
        return LayoutDiffPlanner.draftBaseline(live: map, temporary: temporary, saved: preferences.sectionOrder)
    }

    public func moveDraftItem(key: String, toSection destination: MenuBarSection, beforeKey: String? = nil) {
        guard let item = items.first(where: { $0.identity.persistenceKey == key }),
              !item.isSystemImmovable else {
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

    public func discardDraftChanges() {
        syncDraftFromLive(force: true)
    }

    private func recomputeDraftDirtyFlag() {
        let live = liveSectionOrderMap()
        hasPendingDraftChanges = (live != draftOrder)
    }

    /// Commits the user's edited draft layout to the real macOS menu bar in a single minimal-diff batch.
    public func applyDraftChanges() async {
        guard !isReconciling, !isForwardingPopupClick, !trackingMenu else { return }
        refreshPermissions()

        // 1. Persist desired rules & order.
        var updatedPrefs = preferences
        for sec in MenuBarSection.allCases {
            let keys = draftOrder[sec] ?? []
            updatedPrefs.sectionOrder[sec.rawValue] = keys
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

        if statusBar.isHostedMenuBar() {
            ensureHostedZoneAnchors()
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
        try? await Task.sleep(nanoseconds: 250_000_000)

        func resolveLiveItem(forKey key: String, in liveItems: [MenuBarItemSnapshot]) -> MenuBarItemSnapshot? {
            if let wid = plannedWindowIDByKey[key],
               let byWindow = liveItems.first(where: { $0.windowID == wid }) {
                return byWindow
            }
            return liveItems.first(where: { $0.identity.persistenceKey == key })
        }

        let moverRef = self.mover
        var completedAllSteps = true
        for (idx, step) in steps.enumerated() {
            applyProgressText = tf(.progressApplyingFormat, idx + 1, steps.count)

            let geometry = statusBar.currentGeometry()
            guard SectionClassifier.isGeometryConsistent(geometry) else {
                log(.warning, "隔板几何异常，提前结束本次应用")
                completedAllSteps = false
                break
            }

            let liveItems = scanCurrentItems()
            guard let liveItem = resolveLiveItem(forKey: step.itemKey, in: liveItems) else {
                continue
            }

            let targetPoint: CGPoint?
            if let beforeKey = step.beforeItemKey,
               let neighbor = resolveLiveItem(forKey: beforeKey, in: liveItems),
               !neighbor.isOffscreen {
                if liveItem.currentSection == step.destinationSection,
                   liveItem.frame.maxX <= neighbor.frame.minX + 4,
                   neighbor.frame.minX - liveItem.frame.maxX <= 10 {
                    continue
                }
                targetPoint = CGPoint(x: max(geometry.screenBounds.minX + 16, neighbor.frame.minX - 4), y: neighbor.frame.midY)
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

            guard let dropPt = targetPoint else { continue }
            let bounds = DisplayGeometry.currentScreenBoundsCG().reduce(geometry.screenBounds) { $0.union($1) }
            let outcome = await Task.detached(priority: .userInitiated) {
                moverRef.move(item: liveItem, to: dropPt, screenBounds: bounds)
            }.value

            reconciler.recordMoveOutcome(for: liveItem.identity, outcome: outcome)
            if case .moved = outcome {
                log(.info, "已应用：\(liveItem.displayName) → \(step.destinationSection.displayTitle)")
            } else {
                log(.warning, "移动 \(liveItem.displayName) 未完全生效：\(outcome)")
            }

            try? await Task.sleep(nanoseconds: 85_000_000)
        }

        if permissions.screenRecordingGranted {
            let expandedNow = scanCurrentItems()
            let captured = await captureEngine.captureIcons(for: expandedNow)
            for (k, v) in captured { itemIcons[k] = v }
        }

        statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
        syncExpansionPublishedState()
        try? await Task.sleep(nanoseconds: 200_000_000)
        ensureHostedZoneAnchors()

        self.items = scanCurrentItems()
        syncDraftFromLive(force: true)
        if completedAllSteps {
            log(.healed, "布局应用完成（共处理 \(steps.count) 步调整）")
        } else {
            log(.warning, "布局应用未完成（共 \(steps.count) 步，已中途停止），可再次点击应用重试")
        }
    }

    // MARK: - Rock-Solid Expand / Collapse & Zero-Flicker Popup Bar

    public func handleToggleAction(includeAlwaysHidden: Bool, clickAt: CGPoint? = nil) async {
        // Reconcile / apply / preview refresh restore their own saved expansion state when they finish,
        // which would silently undo a toggle made mid-operation. Popup Bar toggles do not change spacer
        // expansion, so they can still open, close, or move to another display while a hosted repair runs.
        if isReconciling && (includeAlwaysHidden || preferences.expandMode != .popupBar) {
            return
        }
        let now = Date()
        guard now.timeIntervalSince(lastToggleDate) >= 0.12 else { return }
        lastToggleDate = now

        if includeAlwaysHidden || preferences.expandMode == .inline {
            if isPopupBarVisible {
                hidePopupBar()
            }

            if includeAlwaysHidden && preferences.alwaysHiddenEnabled {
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

        if isPopupBarVisible {
            if popupTriggerScreenChanged(clickAt: clickAt) {
                showPopupBarInstant(clickAt: clickAt)
            } else {
                hidePopupBar()
            }
        } else {
            showPopupBarInstant(clickAt: clickAt)
        }
    }

    public func showPopupBarInstant(clickAt: CGPoint? = nil) {
        if items.isEmpty {
            refreshItemsOnly()
        }
        if popupPanel == nil {
            popupPanel = PopupBarPanel(appState: self)
        }
        isPopupBarVisible = true
        let point = clickAt ?? NSEvent.mouseLocation
        popupTriggerScreenBounds = DisplayGeometry.screenBoundsCG(containingAppKit: point)
            ?? DisplayGeometry.screenBoundsCGContainingCursor()
        popupPanel?.show(
            anchoredTo: statusBar.toggleScreenFrameAppKit(containing: point),
            clickAt: point
        )

        if permissions.screenRecordingGranted {
            // Show the panel first. A hosted rescan can take long enough that the next ••• click
            // is still waiting on the main actor and lands on the wrong display.
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.isPopupBarVisible else { return }
                let currentHidden = self.orderedItems(in: .hidden)
                let captured = await self.captureEngine.captureIcons(for: currentHidden)
                guard self.isPopupBarVisible else { return }
                for (k, v) in captured {
                    self.itemIcons[k] = v
                }
            }
        }
    }

    public func hidePopupBar() {
        hoverOpenedAt = nil
        popupPanel?.hidePanel()
        isPopupBarVisible = false
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isPopupBarVisible else { return }
            self.popupPanel?.hidePanel()
        }
    }

    public func collapseAll() {
        autoCollapseTask?.cancel()
        hidePopupBar()
        setExpansionState(hidden: false, alwaysHidden: false)
        ensureHostedZoneAnchors()
        Task { @MainActor [weak self] in
            await self?.collapseManualRevealIfNeeded(force: true)
        }
    }

    // MARK: - Click Forwarding from Popup Bar

    public func forwardPopupClick(to item: MenuBarItemSnapshot, clickType: ForwardedClickType = .leftClick) async {
        guard !isForwardingPopupClick else { return }
        let triggerBounds = popupPanel?.triggerScreenBoundsCG()
            ?? popupTriggerScreenBounds
            ?? DisplayGeometry.screenBoundsCGContainingCursor()
            ?? statusBar.currentGeometry().screenBounds
        isForwardingPopupClick = true
        defer { isForwardingPopupClick = false }
        hidePopupBar()

        // A watched-icon probe can still be settling when the panel accepts a click.
        // Reserve this gesture before yielding; never replay a posted click.
        let deadline = ContinuousClock.now + .seconds(5)
        while isReconciling {
            guard !Task.isCancelled, !isPopupBarVisible, ContinuousClock.now < deadline else {
                log(.warning, "菜单栏布局仍在变化，已取消本次点击")
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard !Task.isCancelled, !isPopupBarVisible else { return }
        refreshPermissions()
        guard permissions.accessibilityGranted else {
            log(.warning, "点击转发需要“辅助功能”权限，请先在设置中授权")
            PermissionManager.requestAccessibility()
            return
        }

        let originallyConcealed = item.currentSection != .shown || item.isOffscreen
        let key = item.identity.persistenceKey
        let watchRevealed = iconWatchSessions[key] != nil
        guard await switchManualReveal(to: originallyConcealed && !watchRevealed ? key : nil) else {
            log(.warning, "未能收回上一项，已取消本次点击")
            return
        }
        // Reveal only the clicked item. Expanding the whole Hidden zone would paint every
        // concealed icon on every native bar.
        if originallyConcealed {
            if statusBar.isHostedMenuBar(), popupReveal.key == key {
                let positions = MenuBarAgentLayout.readPositions()
                originalPopupOrder = MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions)
            }
            await moveWatchedItem(key: item.identity.persistenceKey, to: .shown, trigger: "悬浮条点击")
        }

        let freshItems = items
        // Prefer the exact window so multi-instance apps never receive a click meant for a sibling instance.
        guard let target = freshItems.first(where: {
            $0.pid == item.pid && $0.identity == item.identity && $0.windowID == item.windowID
        }) ?? freshItems.first(where: {
            $0.pid == item.pid && $0.identity == item.identity && $0.processItemIndex == item.processItemIndex
        }), !isPopupBarVisible, !Task.isCancelled else {
            _ = await switchManualReveal(to: nil)
            return
        }
        let forwarderRef = self.clickForwarder
        let bounds = triggerBounds
        let ok = await Task.detached(priority: .userInitiated) {
            forwarderRef.forwardClick(to: target, clickType: clickType, screenBounds: bounds)
        }.value

        if !ok {
            menuCloseTask?.cancel()
            menuInteraction = nil
            _ = await switchManualReveal(to: nil)
        }


        if ok {
            // Start the grace period at delivery, not before potentially slow AX lookups.
            if originallyConcealed { trackForwardedMenu(target) }
            log(.info, "已转发点击至 \(target.displayName)")
        } else {
            log(.warning, "无法转发点击至 \(target.displayName)（图标可能不在屏幕可视范围内）")
        }
    }

    private func popupTriggerScreenChanged(clickAt: CGPoint? = nil) -> Bool {
        let current = clickAt.flatMap { DisplayGeometry.screenBoundsCG(containingAppKit: $0) }
            ?? DisplayGeometry.screenBoundsCGContainingCursor()
        guard let current else { return false }
        guard let locked = popupPanel?.triggerScreenBoundsCG() ?? popupTriggerScreenBounds else { return false }
        return abs(current.minX - locked.minX) > 1 || abs(current.minY - locked.minY) > 1
    }

    // MARK: - Rescue & Refresh

    public func rescueAllIconsNow() async {
        log(.healed, "执行一键自愈：重置退避记录并全面扫描菜单栏")
        reconciler.resetAllBackoffs()
        captureEngine.clearCache()
        await reconcileAndRefresh(trigger: "用户手动自愈", forceCapturePreviews: true, rescueOnly: false)
    }

    public func refreshWithPreviews() async {
        guard !isReconciling, !isForwardingPopupClick, !trackingMenu else { return }
        isReconciling = true
        defer { isReconciling = false }
        await performPreviewRefresh()
    }

    /// Hosted bars can crop folded glyphs from MenuBarAgent without expanding Hidden.
    private func captureHostedPreviewsWithoutExpand() async {
        refreshPermissions()
        guard statusBar.isHostedMenuBar(), permissions.screenRecordingGranted else { return }
        let scanned = await readItems()
        self.items = scanned
        let captured = await captureEngine.captureLiveIcons(for: scanned)
        for (k, v) in captured {
            itemIcons[k] = v
        }
        for item in scanned where itemIcons[item.identity.persistenceKey] == nil {
            itemIcons[item.identity.persistenceKey] = captureEngine.cachedIcon(for: item) ?? captureEngine.fallbackIcon(for: item)
        }
        syncDraftFromLive(force: false)
    }

    /// Temporarily expands all zones to capture previews, then restores the previous expansion state.
    /// Callers must hold `isReconciling` so toggles cannot interleave with the restore.
    private func performPreviewRefresh() async {
        if statusBar.isHostedMenuBar() {
            await captureHostedPreviewsWithoutExpand()
            return
        }
        let prevHidden = isHiddenExpanded
        let prevAlways = isAlwaysHiddenExpanded

        // Keep the hidden spacer present so MenuBarAgent does not drop its saved zone boundary.
        statusBar.setExpanded(hidden: true, alwaysHidden: preferences.alwaysHiddenEnabled, forMovingAnchor: true)
        try? await Task.sleep(nanoseconds: 180_000_000)

        // macOS 27+: items that still do not fit are folded into the system «; open it briefly so they are
        // listed and captured too.
        let peekedOverflow = statusBar.isHostedMenuBar() && HostedMenuBarReader.setOverflowExpanded(true)
        if peekedOverflow {
            try? await Task.sleep(nanoseconds: Self.overflowPeekDelay)
        }
        hasPeekedOverflow = true

        let scanned = scanCurrentItems()
        self.items = scanned
        let captured = await captureEngine.captureIcons(for: scanned)
        for (k, v) in captured {
            itemIcons[k] = v
        }

        if peekedOverflow {
            HostedMenuBarReader.setOverflowExpanded(false)
        }

        statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
        syncExpansionPublishedState()
        try? await Task.sleep(nanoseconds: 120_000_000)
        ensureHostedZoneAnchors()
        await reapplyHostedZoneRulesAfterSpacerSettle(trigger: "预览刷新后复位")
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
        guard pendingRefresh == nil else { return }
        pendingRefresh = Task { @MainActor in
            defer { pendingRefresh = nil }
            let fresh = await readItems(discover: true)
            guard !isReconciling, !isForwardingPopupClick, !trackingMenu else { return }
            items = fresh
            for item in items where itemIcons[item.identity.persistenceKey] == nil {
                itemIcons[item.identity.persistenceKey] = captureEngine.cachedIcon(for: item) ?? captureEngine.fallbackIcon(for: item)
            }
            syncDraftFromLive(force: false)
        }
    }

    // MARK: - Self-Healing Reconciler Loop

    public func reconcileAndRefresh(
        trigger: String,
        quietIfClean: Bool = false,
        forceCapturePreviews: Bool = false,
        rescueOnly: Bool = false
    ) async {
        guard !isReconciling, !isForwardingPopupClick, !trackingMenu else { return }
        isReconciling = true
        defer { isReconciling = false }

        refreshPermissions()
        ensureHostedZoneAnchors()
        let initialGeometry = statusBar.currentGeometry()
        let initialItems = await readItems(discover: true)
        self.items = initialItems

        for item in initialItems where itemIcons[item.identity.persistenceKey] == nil {
            itemIcons[item.identity.persistenceKey] = captureEngine.cachedIcon(for: item) ?? captureEngine.fallbackIcon(for: item)
        }

        let plan = reconciler.planActions(
            items: initialItems,
            preferences: preferences,
            geometry: initialGeometry,
            rescueOnly: rescueOnly,
            revealedItemKeys: revealedWatchKeys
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

        if statusBar.isHostedMenuBar() {
            await reconcileThroughMenuBarAgent(plan.actions, trigger: trigger, forceCapturePreviews: forceCapturePreviews)
            return
        }

        let prevHidden = isHiddenExpanded
        let prevAlways = isAlwaysHiddenExpanded

        if plan.needsTemporaryExpand {
            statusBar.setExpanded(hidden: true, alwaysHidden: preferences.alwaysHiddenEnabled, forMovingAnchor: true)
            try? await Task.sleep(nanoseconds: 240_000_000)
        }

        let expandedGeometry = statusBar.currentGeometry()
        guard SectionClassifier.isGeometryConsistent(expandedGeometry) else {
            if plan.needsTemporaryExpand {
                statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
                syncExpansionPublishedState()
            }
            return
        }

        let expandedItems = scanCurrentItems()
        let byIdentity = Dictionary(expandedItems.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let moverRef = self.mover

        for action in plan.actions {
            guard let liveItem = byIdentity[action.item.identity] else { continue }
            // Every completed move shifts the spacers, so re-read their frames before computing the next drop point.
            let geometry = statusBar.currentGeometry()
            guard SectionClassifier.isGeometryConsistent(geometry) else {
                log(.warning, "[\(trigger)] 隔板几何异常，提前结束本次归位")
                break
            }
            guard let dropPoint = SectionClassifier.dropPoint(for: action.destination, geometry: geometry) else {
                continue
            }

            let bounds = DisplayGeometry.currentScreenBoundsCG().reduce(geometry.screenBounds) { $0.union($1) }
            let outcome = await Task.detached(priority: .userInitiated) {
                moverRef.move(item: liveItem, to: dropPoint, screenBounds: bounds)
            }.value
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

        if forceCapturePreviews && permissions.screenRecordingGranted {
            let captured = await captureEngine.captureIcons(for: scanCurrentItems())
            for (k, v) in captured { itemIcons[k] = v }
        }

        if plan.needsTemporaryExpand {
            statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
            syncExpansionPublishedState()
            try? await Task.sleep(nanoseconds: 180_000_000)
            ensureHostedZoneAnchors()
        }

        self.items = scanCurrentItems()
        syncDraftFromLive(force: false)
    }

    // MARK: - macOS 27+ MenuBarAgent positions

    /// macOS 27+: whether the Layout Manager still needs one full scan, since folded items are only listed
    /// after they have been seen once.
    public var needsOverflowPeek: Bool {
        !hasPeekedOverflow && statusBar.isHostedMenuBar()
    }

    /// Restores Hidden / Always Hidden spacer slots after macOS 27 drops them while the bar is expanded.
    private func ensureHostedZoneAnchors() {
        guard !trackingMenu else { return }
        statusBar.ensureHiddenSpacerPresent()
        guard statusBar.isHostedMenuBar(), let anchors = statusBar.menuBarAgentAnchors() else { return }
        let positions = MenuBarAgentLayout.readPositions()
        var missing = MenuBarAgentLayout.missingAnchorPositions(
            anchors: anchors,
            toggleKey: statusBar.menuBarAgentToggleKey(),
            positions: positions
        )
        if let bundleID = Bundle.main.bundleIdentifier,
           missing[anchors.hiddenSpacerKey] ?? positions[anchors.hiddenSpacerKey] != nil {
            let fillKeys = statusBar.overflowFillAutosaveNames().map {
                MenuBarAgentLayout.statusKey(bundleID: bundleID, autosaveName: $0)
            }
            let fillUpdates = MenuBarAgentLayout.positionsPinningHiddenFillers(
                fillKeys: fillKeys,
                anchors: anchors,
                positions: positions.merging(missing) { _, new in new }
            )
            for (key, position) in fillUpdates {
                missing[key] = position
            }
        }
        guard !missing.isEmpty else { return }
        if MenuBarAgentLayout.writePositions(missing) {
            log(.info, "已恢复菜单栏分区隔板位置")
        } else {
            log(.warning, "无法恢复菜单栏分区隔板位置")
        }
    }

    /// macOS 27 can rewrite Hidden spacer slots after a collapse. Items that were just hidden then sit
    /// on the Shown side of the new boundary. Only those leaked items are moved back; Shown items stay put.
    private func reapplyHostedZoneRulesAfterSpacerSettle(trigger: String) async {
        guard statusBar.isHostedMenuBar(), !statusBar.isHiddenExpanded else { return }
        guard !isReconciling, !isForwardingPopupClick, !trackingMenu else { return }
        guard let anchors = statusBar.menuBarAgentAnchors() else { return }
        for _ in 0..<2 {
            ensureHostedZoneAnchors()
            let fresh = await readItems()
            guard !isForwardingPopupClick, !isReconciling, !trackingMenu, !statusBar.isHiddenExpanded else { return }
            let positions = MenuBarAgentLayout.readPositions()
            let leaked = hostedLeakedItems(items: fresh, positions: positions, anchors: anchors)
            guard !leaked.isEmpty else { return }
            items = fresh
            isReconciling = true
            await reconcileThroughMenuBarAgent(leaked, trigger: trigger, forceCapturePreviews: false)
            isReconciling = false
        }
    }

    /// Hidden or Always Hidden items whose saved position is currently on the Shown side.
    private func hostedLeakedItems(
        items: [MenuBarItemSnapshot],
        positions: [String: Int],
        anchors: MenuBarAgentLayout.ZoneAnchors
    ) -> [ReconcileAction] {
        var leaked: [ReconcileAction] = []
        var seen = Set<String>()
        for item in items where !item.isSystemImmovable {
            guard let agentKey = item.menuBarAgentKey, let position = positions[agentKey],
                  let liveSection = MenuBarAgentLayout.section(ofPosition: position, positions: positions, anchors: anchors) else {
                continue
            }
            seen.insert(item.identity.persistenceKey)
            let revealed = revealedWatchKeys.contains(item.identity.persistenceKey)
            let desired = revealed ? MenuBarSection.shown : preferences.desiredSection(for: item.identity)
            let visibleOnBar = !item.isOffscreen && item.frame.width > 1 && item.frame.height > 1
            guard desired != .shown, liveSection == .shown || item.currentSection == .shown || visibleOnBar else { continue }
            leaked.append(ReconcileAction(item: item, destination: desired, reason: .enforcingUserRule))
        }
        for item in hostedItemsMatchingSavedRules(positions: positions, anchors: anchors) where !seen.contains(item.identity.persistenceKey) {
            guard let agentKey = item.menuBarAgentKey, let position = positions[agentKey],
                  let liveSection = MenuBarAgentLayout.section(ofPosition: position, positions: positions, anchors: anchors) else {
                continue
            }
            let revealed = revealedWatchKeys.contains(item.identity.persistenceKey)
            let desired = revealed ? MenuBarSection.shown : preferences.desiredSection(for: item.identity)
            guard desired != .shown, liveSection == .shown else { continue }
            leaked.append(ReconcileAction(item: item, destination: desired, reason: .enforcingUserRule))
        }
        return leaked
    }

    /// macOS 27+: applies the draft by rewriting MenuBarAgent's saved positions in one write, which also
    /// moves items folded into the « overflow that Cmd+drag cannot reach.
    private func applyDraftThroughMenuBarAgent() async {
        ensureHostedZoneAnchors()
        guard let anchors = statusBar.menuBarAgentAnchors() else { return }
        isReconciling = true
        defer {
            isReconciling = false
            applyProgressText = nil
        }
        applyProgressText = t(.progressPreparing)

        let agentKeys = Dictionary(
            items.compactMap { item in item.menuBarAgentKey.map { (item.identity.persistenceKey, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        let positions = MenuBarAgentLayout.readPositions()
        let order = MenuBarAgentLayout.order(
            draft: draftOrder,
            agentKeys: agentKeys,
            anchors: anchors,
            toggleKey: statusBar.menuBarAgentToggleKey(),
            positions: positions
        )
        guard let changed = writeMenuBarAgentOrder(order, positions: positions) else {
            log(.warning, "写入系统菜单栏位置失败，布局未应用")
            return
        }
        if changed > 0 {
            await restartMenuBarAgentToApplyLayout()
            ensureHostedZoneAnchors()
        }
        items = await readItems()
        let misplaced = items.filter { item in
            agentKeys[item.identity.persistenceKey] != nil
                && draftOrder[item.currentSection]?.contains(item.identity.persistenceKey) == false
        }
        let unmovable = draftOrder.values.joined().filter { agentKeys[$0] == nil }.count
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

    /// macOS 27+: moves misplaced items into their zones by rewriting MenuBarAgent's saved positions.
    /// Items folded into the « overflow by a crowded bar but already in the right zone are left alone.
    private func reconcileThroughMenuBarAgent(_ actions: [ReconcileAction], trigger: String, forceCapturePreviews: Bool) async {
        let pending = actions.filter { action in
            guard let position = action.item.menuBarAgentKey,
                  !items.contains(where: { $0.menuBarAgentKey == position && $0.pid != action.item.pid }) else {
                return false
            }
            if action.item.currentSection != action.destination { return true }
            // Saved Hidden positions can still paint on the bar while spacers settle after launch.
            return action.destination != .shown && !action.item.isOffscreen && action.item.frame.width > 1
        }
        if !pending.isEmpty, let anchors = statusBar.menuBarAgentAnchors() {
            ensureHostedZoneAnchors()
            let positions = MenuBarAgentLayout.readPositions()
            let moves = Dictionary(pending.map { ($0.item.menuBarAgentKey!, $0.destination) }, uniquingKeysWith: { first, _ in first })
            let keys = MenuBarAgentLayout.repairKeys(
                active: Set(items.compactMap(\.menuBarAgentKey)).union(moves.keys),
                anchors: anchors, toggle: statusBar.menuBarAgentToggleKey(), positions: positions
            )

            let restoresActiveTarget = pending.count == 1 && pending[0].destination == .shown
                && pending[0].item.id == menuInteraction?.key && pending[0].item.pid == menuInteraction?.pid
            var planned = MenuBarAgentLayout.order(moving: moves, in: MenuBarAgentLayout.currentOrder(of: keys, positions: positions), anchors: anchors)
            if let order = planned, pending.count == 1, pending[0].destination == .hidden,
               pending[0].item.id == popupReveal.key, let key = pending[0].item.menuBarAgentKey {
                planned = MenuBarAgentLayout.restoring(key, original: originalPopupOrder, moved: order, anchors: anchors)
            }
            if let planned, writeMenuBarAgentOrder(planned, positions: positions, restoresActiveTarget: restoresActiveTarget) != nil {
                ensureHostedZoneAnchors()
                let deadline = ContinuousClock.now + .seconds(2)
                repeat {
                    items = await readItems()
                    let ready = pending.allSatisfy { action in
                        items.contains { $0.pid == action.item.pid && $0.id == action.item.id &&
                            $0.currentSection == action.destination && $0.isOffscreen == (action.destination != .shown) }
                    }
                    if ready || trackingMenu || Task.isCancelled || ContinuousClock.now >= deadline { break }
                    try? await Task.sleep(for: .milliseconds(60))
                } while true
                for action in pending {
                    let live = items.first { $0.identity == action.item.identity }
                    if let live, live.currentSection == action.destination,
                       live.isOffscreen == (action.destination != .shown) {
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

    /// macOS 27+: MenuBarAgent reads its saved positions only when it starts, so rewritten positions have no
    /// effect on the live bar until it restarts. Skipped when it was restarted moments ago.
    private func restartMenuBarAgentToApplyLayout() async {
        if let last = lastMenuBarAgentRestart, Date().timeIntervalSince(last) < Self.menuBarAgentRestartCooldown {
            log(.warning, "系统菜单栏代理刚刚重启过，新布局将在下次重启代理后生效")
            return
        }
        lastMenuBarAgentRestart = Date()
        applyProgressText = t(.progressPreparing)
        if await HostedMenuBarReader.restartMenuBarAgent() {
            log(.info, "已重启系统菜单栏代理，新布局生效")
        } else {
            log(.warning, "重启系统菜单栏代理失败，新布局需要注销后重新登录才会生效")
        }
    }

    /// Writes the positions that produce a right-to-left order; clock and Control Center keep theirs.
    /// - Returns: Number of rewritten positions, or nil when the write did not stick.
    private func writeMenuBarAgentOrder(_ order: [String], positions: [String: Int], restoresActiveTarget: Bool = false) -> Int? {
        guard restoresActiveTarget || !trackingMenu else { return nil }
        var fixed = Set(items.filter(\.isSystemImmovable).compactMap(\.menuBarAgentKey))
        if let toggle = statusBar.menuBarAgentToggleKey() {
            fixed.insert(toggle)
        }
        if let anchors = statusBar.menuBarAgentAnchors() {
            fixed.insert(anchors.hiddenSpacerKey)
            if let alwaysHidden = anchors.alwaysHiddenSpacerKey {
                fixed.insert(alwaysHidden)
            }
        }
        let updates = MenuBarAgentLayout.plannedPositions(for: order.map {
            MenuBarAgentLayout.Slot(key: $0, position: positions[$0], isFixed: fixed.contains($0))
        })
        guard MenuBarAgentLayout.writePositions(updates) else { return nil }
        scanRevision &+= 1
        return updates.count
    }

    // MARK: - Icon Change Watch

    public func watchLabel(for item: MenuBarItemSnapshot) -> String {
        guard preferences.watchedItemKeys.contains(item.id),
              iconWatchBaselines.loadImage(for: item.id) == nil else { return item.displayName }
        return item.displayName + " · " + t(iconWatchBaselines.loadSignal(for: item.id) == nil
            ? .watchNeedsBaseline : .watchTitleOnly)
    }

    /// Periodically compares watched menu bar glyphs with their saved baselines and reveals mismatches.
    private func startIconWatchLoop() {
        iconWatchTask?.cancel()
        iconWatchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.iconWatchInterval)
                await self?.evaluateIconWatches()
            }
        }
    }

    /// Saves the current live look of every watched item as the default appearance.
    public func recaptureWatchBaselines() async {
        refreshPermissions()
        guard permissions.screenRecordingGranted else {
            log(.warning, "保存默认外观需要“屏幕录制”权限")
            return
        }
        let glyphs = await captureWatchedLiveGlyphs(manualBaseline: true)
        let slots = await Task.detached { HostedMenuBarReader.readHostedSlots() }.value
        var saved = 0
        for key in preferences.watchedItemKeys {
            guard let image = glyphs[key], iconWatchBaselines.saveImage(image, for: key) else { continue }
            dockBadgeWatch.reset(key)
            if let signal = watchSignal(for: key, slots: slots) {
                _ = iconWatchBaselines.saveSignal(signal, for: key)
            }
            iconWatchSuppressedUntilMatch.remove(key)
            iconWatchPendingMismatch.remove(key)
            saved += 1
        }
        await restoreIconWatchProbes()
        if saved > 0 {
            log(.info, "已保存 \(saved) 个监视图标的默认外观")
        } else {
            log(.warning, "未能保存监视图标的默认外观")
        }
    }

    /// Captures watched items, reveals those that no longer match, and restores them when the session ends.
    public func evaluateIconWatches() async {
        guard !isEvaluatingIconWatches else { return }
        guard IconWatchProbePolicy.shouldEvaluate(launchedAt: launchedAt) else { return }
        guard !isReconciling, !isForwardingPopupClick, !trackingMenu, !statusBar.isHiddenExpanded,
              !isPopupBarVisible else { return }
        isEvaluatingIconWatches = true
        defer { isEvaluatingIconWatches = false }

        let watched = Set(preferences.watchedItemKeys)
        var sessionsToRestore: [IconWatchRevealSession] = []

        for (key, session) in iconWatchSessions where !watched.contains(key) {
            sessionsToRestore.append(session)
            iconWatchSessions.removeValue(forKey: key)
            iconWatchSuppressedUntilMatch.remove(key)
            iconWatchPendingMismatch.remove(key)
        }

        // Expiration must not depend on the ability to obtain a fresh screenshot or baseline.
        refreshPermissions()
        for (key, existing) in iconWatchSessions {
            let session = refreshedWatchSession(existing)
            if session.shouldEnd(now: Date(), currentlyMatchesBaseline: nil, mode: preferences.iconWatchShowMode) {
                sessionsToRestore.append(session)
                iconWatchSessions.removeValue(forKey: key)
                iconWatchSuppressedUntilMatch.insert(key)
            }
        }
        await restoreWatchSessions(sessionsToRestore)
        guard !watched.isEmpty, permissions.accessibilityGranted, permissions.screenRecordingGranted else {
            iconWatchPendingMismatch.removeAll()
            return
        }
        sessionsToRestore.removeAll()
        let glyphs = await captureWatchedLiveGlyphs(manualBaseline: false)
        let owners = Dictionary(grouping: items, by: \.pid)
        let candidates = items.filter { watched.contains($0.id) && owners[$0.pid]?.count == 1 }
        let badges = await Task.detached(priority: .utility) {
            HostedMenuBarReader.dockBadges(for: Set(candidates.map(\.pid)))
        }.value
        let slots = await Task.detached(priority: .utility) { HostedMenuBarReader.readHostedSlots() }.value
        guard !isForwardingPopupClick, !isReconciling, !trackingMenu, !isPopupBarVisible,
              watched == Set(preferences.watchedItemKeys) else {
            await restoreIconWatchProbes()
            return
        }
        let now = Date()
        let liveByKey = Dictionary(items.map { ($0.identity.persistenceKey, $0) }, uniquingKeysWith: { first, _ in first })

        for key in watched {
            guard pendingWatchRestores[key] == nil else { continue }
            let liveSignal = watchSignal(for: key, slots: slots)
            let badge = dockBadgeWatch.matches(key: key, label: liveByKey[key].flatMap { badges[$0.pid] })
            if iconWatchBaselines.loadImage(for: key) == nil, iconWatchBaselines.loadSignal(for: key) == nil,
               iconWatchSessions[key] == nil, !iconWatchSuppressedUntilMatch.contains(key), badge != false {
                if let image = glyphs[key] {
                    _ = iconWatchBaselines.saveImage(image, for: key)
                }
                if let liveSignal {
                    _ = iconWatchBaselines.saveSignal(liveSignal, for: key)
                }
                iconWatchPendingMismatch.remove(key)
                continue
            }
            let baseline = iconWatchBaselines.loadImage(for: key)
            let nativeMatch = IconWatchObservation.matchesBaseline(
                liveImage: glyphs[key],
                baselineImage: baseline,
                liveSignal: liveSignal,
                baselineSignal: iconWatchBaselines.loadSignal(for: key)
            )
            let matches = badge == false ? false : nativeMatch ?? badge
            guard let matches else {
                // Missing pixels and AX data are not evidence of a change.
                iconWatchPendingMismatch.remove(key)
                continue
            }
            if matches {
                iconWatchPendingMismatch.remove(key)
                iconWatchSuppressedUntilMatch.remove(key)
                if iconWatchBaselines.loadSignal(for: key) == nil,
                   let signal = watchSignal(for: key, slots: slots) {
                    _ = iconWatchBaselines.saveSignal(signal, for: key)
                }
            }

            if let existing = iconWatchSessions[key] {
                let session = refreshedWatchSession(existing)
                iconWatchSessions[key] = session
                if session.shouldEnd(now: now, currentlyMatchesBaseline: matches, mode: preferences.iconWatchShowMode) {
                    sessionsToRestore.append(session)
                    iconWatchSessions.removeValue(forKey: key)
                    if IconWatchRevealGate.shouldSuppressUntilMatch(
                        mode: preferences.iconWatchShowMode,
                        currentlyMatchesBaseline: matches
                    ) {
                        iconWatchSuppressedUntilMatch.insert(key)
                    }
                    log(.info, "图标变化提醒结束：\(liveByKey[key]?.displayName ?? key)")
                } else if liveByKey[key]?.currentSection != .shown || liveByKey[key]?.isOffscreen == true {
                    await moveWatchedItem(key: key, to: .shown, trigger: "图标变化提醒")
                }
                continue
            }

            guard IconWatchRevealGate.shouldStartReveal(
                currentlyMatchesBaseline: matches,
                suppressedUntilMatch: iconWatchSuppressedUntilMatch.contains(key),
                mode: preferences.iconWatchShowMode
            ), let item = liveByKey[key], !item.isSystemImmovable else {
                continue
            }
            if !IconWatchProbePolicy.shouldRevealMismatch(
                previousMismatch: iconWatchPendingMismatch.contains(key),
                currentlyMatchesBaseline: matches
            ) {
                iconWatchPendingMismatch.insert(key)
                continue
            }
            iconWatchPendingMismatch.remove(key)
            let expiresAt: Date? = preferences.iconWatchShowMode == .timed
                ? now.addingTimeInterval(preferences.iconWatchDurationSeconds)
                : nil
            iconWatchSessions[key] = IconWatchRevealSession(
                itemKey: key,
                previousSection: iconWatchProbeRestore[key] ?? preferences.explicitRule(for: item.identity) ?? item.currentSection,
                previousRule: preferences.explicitRule(for: item.identity),
                startedAt: now,
                expiresAt: expiresAt
            )
            log(.healed, "图标已变化，暂时回到主菜单栏：\(item.displayName)")
            await moveWatchedItem(key: key, to: .shown, trigger: "图标变化提醒")
        }

        await restoreWatchSessions(sessionsToRestore)
        await restoreIconWatchProbes()
    }

    /// Rebuilds a live session after the owner changes show mode or duration.
    private func refreshedWatchSession(_ session: IconWatchRevealSession) -> IconWatchRevealSession {
        let expiresAt: Date? = preferences.iconWatchShowMode == .timed
            ? session.startedAt.addingTimeInterval(preferences.iconWatchDurationSeconds)
            : nil
        return IconWatchRevealSession(
            itemKey: session.itemKey,
            previousSection: session.previousSection,
            previousRule: session.previousRule,
            startedAt: session.startedAt,
            expiresAt: expiresAt
        )
    }

    /// Puts revealed items back in their previous zone unless the owner changed that item's saved rule.
    private func restoreWatchSessions(_ sessions: [IconWatchRevealSession]) async {
        for session in sessions { pendingWatchRestores[session.itemKey] = session }
        guard !pendingWatchRestores.isEmpty, permissions.accessibilityGranted else { return }
        self.items = await readItems()
        for (key, session) in pendingWatchRestores {
            guard !trackingMenu, !isForwardingPopupClick, !isReconciling else { return }
            guard let item = items.first(where: { $0.id == key }) else { continue }
            if key == popupReveal.key || !session.shouldRestorePreviousZone(currentRule: preferences.explicitRule(for: item.identity)) {
                pendingWatchRestores.removeValue(forKey: key)
                continue
            }
            var destination = session.previousSection
            if destination == .alwaysHidden && !preferences.alwaysHiddenEnabled {
                destination = .hidden
            }
            await moveWatchedItem(key: session.itemKey, to: destination, trigger: "图标变化提醒结束")
            if items.contains(where: { $0.id == key && $0.currentSection == destination }) {
                pendingWatchRestores.removeValue(forKey: key)
            }
        }
    }

    /// Hosted button title for one watched item, looked up by pid so lookalike icons stay distinct.
    private func watchSignal(for key: String, slots: [HostedMenuBarReader.HostedSlot]) -> String? {
        guard let item = items.first(where: { $0.identity.persistenceKey == key }) else { return nil }
        return HostedMenuBarReader.signal(forPID: item.pid, itemIndex: item.processItemIndex, slots: slots)
    }

    /// Live menu bar glyphs for watched items. Only use slots the system still renders.
    private func captureWatchedLiveGlyphs(manualBaseline: Bool) async -> [String: CGImage] {
        let watched = Set(preferences.watchedItemKeys)
        guard !watched.isEmpty else { return [:] }

        let fresh = await readItems()
        guard !isReconciling, !isForwardingPopupClick, !trackingMenu, !isPopupBarVisible else { return [:] }
        self.items = fresh
        var glyphs = await captureLiveGlyphs(for: items.filter { watched.contains($0.identity.persistenceKey) })
        await revealUnsampleableWatchedItems(glyphs: glyphs, manualBaseline: manualBaseline)
        if !iconWatchProbeRestore.isEmpty {
            let probed = items.filter { iconWatchProbeRestore[$0.identity.persistenceKey] != nil }
            let probedGlyphs = await captureLiveGlyphs(for: probed)
            for (key, image) in probedGlyphs {
                glyphs[key] = image
            }
        }
        return glyphs
    }

    /// Captures live menu bar glyphs and keeps only real hosted or window captures.
    private func captureLiveGlyphs(for items: [MenuBarItemSnapshot]) async -> [String: CGImage] {
        guard !items.isEmpty else { return [:] }
        let captured = await captureEngine.captureLiveIcons(for: items)
        var glyphs: [String: CGImage] = [:]
        for (key, icon) in captured where icon.isLiveMenuBarCapture {
            if let image = icon.image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                glyphs[key] = image
                itemIcons[key] = icon
            }
        }
        return glyphs
    }

    /// Shows watched items that are folded away and still have no live crop, without expanding Hidden.
    private func revealUnsampleableWatchedItems(glyphs: [String: CGImage], manualBaseline: Bool) async {
        guard permissions.accessibilityGranted, !trackingMenu, !isForwardingPopupClick, !isPopupBarVisible, !isReconciling else { return }
        let watched = Set(preferences.watchedItemKeys)
        var keys: [String] = []
        for item in items where watched.contains(item.identity.persistenceKey) {
            let key = item.identity.persistenceKey
            guard iconWatchSessions[key] == nil, popupReveal.key != key else { continue }
            guard IconWatchHiddenSamplePolicy.needsTemporaryReveal(
                isOffscreen: item.isOffscreen,
                section: item.currentSection,
                hasLiveGlyph: glyphs[key] != nil,
                manualBaseline: manualBaseline
            ) else { continue }
            var destination = preferences.explicitRule(for: item.identity) ?? item.currentSection
            if destination == .alwaysHidden && !preferences.alwaysHiddenEnabled {
                destination = .hidden
            }
            guard destination != .shown else { continue }
            iconWatchProbeRestore[key] = destination
            keys.append(key)
        }
        guard !keys.isEmpty else { return }
        await moveWatchedItems(keys, to: .shown, trigger: "图标监视采样")
    }

    /// Puts probe-revealed items back unless a watch session or popup click still needs them shown.
    private func restoreIconWatchProbes() async {
        let pending = iconWatchProbeRestore
        guard !pending.isEmpty else { return }
        var remaining: [String: MenuBarSection] = [:]
        for (key, destination) in pending {
            if iconWatchSessions[key] != nil || popupReveal.key == key {
                continue
            }
            remaining[key] = destination
        }
        iconWatchProbeRestore.removeAll()
        guard !remaining.isEmpty, !trackingMenu, !isForwardingPopupClick else {
            for (key, destination) in remaining {
                iconWatchProbeRestore[key] = destination
            }
            return
        }
        let grouped = Dictionary(grouping: remaining.keys, by: { remaining[$0]! })
        for (destination, keys) in grouped {
            await moveWatchedItems(Array(keys), to: destination, trigger: "图标监视采样结束")
        }
    }

    private func collapseManualRevealIfNeeded(force: Bool = false) async {
        guard popupReveal.key != nil else { return }
        if force { forceManualRestore = true }
        guard forceManualRestore || preferences.collapseAfterPopupClick,
              !trackingMenu, !isForwardingPopupClick, !isReconciling else { return }
        isForwardingPopupClick = true
        defer { isForwardingPopupClick = false }
        _ = await switchManualReveal(to: nil)
    }

    /// Keep the old target protected until its restore has been verified.
    private func switchManualReveal(to next: String?) async -> Bool {
        var candidate = popupReveal
        let generation = menuInteraction?.generation
        if let key = candidate.replace(with: next, watches: Set(iconWatchSessions.keys)) {
            items = await readItems()
            let ownerExited = menuInteraction.map { NSRunningApplication(processIdentifier: $0.pid) == nil } ?? false
            if !ownerExited {
                guard let item = items.first(where: { $0.id == key }),
                      menuInteraction?.pid == nil || item.pid == menuInteraction?.pid,
                      !trackingMenu else { return false }
                var destination = preferences.explicitRule(for: item.identity) ?? .hidden
                if destination == .alwaysHidden && !preferences.alwaysHiddenEnabled { destination = .hidden }
                if destination != .shown {
                    refreshMenuReplicas()
                    // AXMenu children can persist after dismissal. Only live windows prove visibility.
                    guard generation == menuInteraction?.generation, !trackingMenu else { return false }
                    await moveWatchedItem(key: key, to: destination, trigger: "悬浮条点击后收回")
                    let live = items.first { $0.id == key }
                    let ownerRunning = menuInteraction.map { NSRunningApplication(processIdentifier: $0.pid) != nil } ?? false
                    if let current = menuInteraction, current.key == key, ownerRunning,
                       current.needsRevealAfterRestore(started: generation, observedPID: live?.pid, section: live?.currentSection),
                       statusBar.isHostedMenuBar() {
                        // The position write preceded the second click. Undo only that target's move.
                        // A missing post-write sample still counts: the icon must not stay hidden.
                        await moveWatchedItem(key: key, to: .shown, trigger: "菜单交互续期")
                        return false
                    }
                    guard generation == menuInteraction?.generation, !trackingMenu else { return false }
                    if let current = menuInteraction {
                        guard current.confirmsRestore(started: generation,
                            ownerRunning: NSRunningApplication(processIdentifier: current.pid) != nil,
                            observedPID: live?.pid, section: live?.currentSection, destination: destination)
                        else { return false }
                    } else if live?.currentSection != destination { return false }
                }
            }
        }
        guard generation == menuInteraction?.generation else { return false }
        if next != popupReveal.key {
            originalPopupOrder = []
            menuInteraction = nil
            menuCloseTask?.cancel()
            forceManualRestore = false
        }
        popupReveal = candidate
        return true
    }

    /// Moves one watched item into `destination` using the same hosted or drag path as layout apply.
    private func moveWatchedItem(key: String, to destination: MenuBarSection, trigger: String) async {
        await moveWatchedItems([key], to: destination, trigger: trigger)
    }

    /// Moves watched items that share a destination. Hosted bars rewrite MenuBarAgent once for the batch.
    private func moveWatchedItems(_ keys: [String], to destination: MenuBarSection, trigger: String) async {
        guard permissions.accessibilityGranted, !keys.isEmpty else { return }
        if !statusBar.isHostedMenuBar() { self.items = scanCurrentItems() }
        let moving = keys.compactMap { key -> MenuBarItemSnapshot? in
            guard let item = items.first(where: { $0.identity.persistenceKey == key }), !item.isSystemImmovable else {
                return nil
            }
            if item.currentSection == destination && !(destination == .shown && item.isOffscreen) {
                return nil
            }
            return item
        }
        guard !moving.isEmpty else { return }

        let alreadyReconciling = isReconciling
        if !alreadyReconciling {
            isReconciling = true
        }
        defer {
            if !alreadyReconciling {
                isReconciling = false
            }
        }

        if statusBar.isHostedMenuBar() {
            await reconcileThroughMenuBarAgent(
                moving.map { ReconcileAction(item: $0, destination: destination, reason: .enforcingUserRule) },
                trigger: trigger,
                forceCapturePreviews: false
            )
            return
        }

        for item in moving {
            await dragWatchedItem(item, to: destination, trigger: trigger)
        }
    }

    /// Legacy drag path for one watched item on macOS 14–26.
    private func dragWatchedItem(_ item: MenuBarItemSnapshot, to destination: MenuBarSection, trigger: String) async {

        let prevHidden = isHiddenExpanded
        let prevAlways = isAlwaysHiddenExpanded
        statusBar.setExpanded(hidden: true, alwaysHidden: preferences.alwaysHiddenEnabled, forMovingAnchor: true)
        syncExpansionPublishedState()
        try? await Task.sleep(nanoseconds: 240_000_000)

        let geometry = statusBar.currentGeometry()
        guard SectionClassifier.isGeometryConsistent(geometry),
              let dropPoint = SectionClassifier.dropPoint(for: destination, geometry: geometry) else {
            statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
            syncExpansionPublishedState()
            return
        }

        let liveItems = scanCurrentItems()
        guard let liveItem = liveItems.first(where: { $0.identity.persistenceKey == item.identity.persistenceKey }) else {
            statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
            syncExpansionPublishedState()
            return
        }

        let moverRef = self.mover
        let bounds = DisplayGeometry.currentScreenBoundsCG().reduce(geometry.screenBounds) { $0.union($1) }
        let outcome = await Task.detached(priority: .userInitiated) {
            moverRef.move(item: liveItem, to: dropPoint, screenBounds: bounds)
        }.value
        reconciler.recordMoveOutcome(for: liveItem.identity, outcome: outcome)
        if case .moved = outcome {
            log(.info, "[\(trigger)] \(liveItem.displayName) → \(destination.displayTitle)")
        } else {
            log(.warning, "[\(trigger)] 移动 \(liveItem.displayName) 未完全生效：\(outcome)")
        }

        statusBar.setExpanded(hidden: prevHidden, alwaysHidden: prevAlways)
        syncExpansionPublishedState()
        try? await Task.sleep(nanoseconds: 180_000_000)
        ensureHostedZoneAnchors()
        await reapplyHostedZoneRulesAfterSpacerSettle(trigger: trigger)
        self.items = scanCurrentItems()
    }

    // MARK: - Helpers

    /// Builds snapshots for saved rules whose items are folded away and missing from the latest scan.
    private func hostedItemsMatchingSavedRules(
        positions: [String: Int],
        anchors: MenuBarAgentLayout.ZoneAnchors
    ) -> [MenuBarItemSnapshot] {
        var result: [MenuBarItemSnapshot] = []
        let running = NSWorkspace.shared.runningApplications
        for persistenceKey in preferences.itemRules.keys {
            let parts = persistenceKey.split(separator: "#", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let ownerKey = parts[0]
            let suffix = parts[1]
            guard !suffix.hasPrefix("instance:") else { continue }
            let itemIndex = Int(suffix) ?? 0
            let hintTitle = Int(suffix) == nil ? suffix : nil
            let owners = running.filter { $0.bundleIdentifier == ownerKey || $0.localizedName == ownerKey }
            guard owners.count == 1, let app = owners.first else { continue }
            let aliases = MenuBarAgentLayout.identityAliases(
                bundleID: app.bundleIdentifier,
                ownerName: app.localizedName ?? ownerKey
            )
            let keys = MenuBarAgentLayout.statusKeys(matching: aliases, in: positions)
            guard let agentKey = MenuBarAgentLayout.agentKey(
                forRule: preferences.itemRules[persistenceKey],
                itemIndex: itemIndex, keys: keys, positions: positions, anchors: anchors
            ) else { continue }
            guard let position = positions[agentKey],
                  let section = MenuBarAgentLayout.section(ofPosition: position, positions: positions, anchors: anchors) else {
                continue
            }
            let identity = MenuBarItemIdentity(ownerKey: ownerKey, itemIndex: itemIndex, hintTitle: hintTitle)
            result.append(MenuBarItemSnapshot(
                windowID: HostedMenuBarReader.syntheticWindowID(pid: app.processIdentifier, persistenceKey: persistenceKey),
                pid: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                ownerName: app.localizedName ?? ownerKey,
                windowTitle: "",
                identity: identity,
                frame: .zero,
                isOffscreen: true,
                isSystemImmovable: false,
                currentSection: section,
                customDisplayName: app.localizedName,
                menuBarAgentKey: agentKey
            ))
        }
        return result
    }

    /// Full discovery on launch/reconcile. For a position change only query known owners.
    /// AX reads may block for the entire per-app timeout, so never run them on the event tap.
    private func readItems(discover: Bool = false) async -> [MenuBarItemSnapshot] {
        guard statusBar.isHostedMenuBar() else { return scanCurrentItems() }
        let revision = scanRevision
        let screens = DisplayGeometry.currentScreenBoundsCG()
        let owners = discover || items.isEmpty ? nil : Set(items.map(\.pid))
        let entries = await Task.detached(priority: .userInitiated) {
            HostedMenuBarReader.readVisibleEntries(excluding: ProcessInfo.processInfo.processIdentifier,
                                                   owners: owners, screens: screens)
        }.value
        guard revision == scanRevision, screens == DisplayGeometry.currentScreenBoundsCG() else { return items }
        return scanCurrentItems(entries: entries)
    }

    private func scanCurrentItems(entries: [HostedMenuBarReader.Entry]? = nil) -> [MenuBarItemSnapshot] {
        let geometry = statusBar.currentGeometry()
        let scanned = scanner.scan(
            geometry: geometry,
            language: preferences.language,
            ownWindowIDs: statusBar.ownWindowIDs(),
            hostedMenuBar: statusBar.isHostedMenuBar(),
            hostedAnchors: statusBar.menuBarAgentAnchors(),
            hostedEntries: entries
        )
        guard statusBar.isHostedMenuBar(), let anchors = statusBar.menuBarAgentAnchors() else { return scanned }
        let known = Set(scanned.map(\.id))
        let knownPositions = Set(scanned.compactMap(\.menuBarAgentKey))
        let folded = hostedItemsMatchingSavedRules(positions: MenuBarAgentLayout.readPositions(), anchors: anchors)
            .filter { item in
                item.currentSection != .shown && !known.contains(item.id)
                    && item.menuBarAgentKey.map { !knownPositions.contains($0) } == true
            }
        return MenuBarItemSnapshot.distinguishingOwners(scanned + folded)
    }

    private func setExpansionState(hidden: Bool, alwaysHidden: Bool) {
        statusBar.setExpanded(hidden: hidden, alwaysHidden: alwaysHidden)
        syncExpansionPublishedState()
        if !hidden {
            ensureHostedZoneAnchors()
            Task { @MainActor [weak self] in
                await self?.reapplyHostedZoneRulesAfterSpacerSettle(trigger: "收起后复位")
            }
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
                if self.trackingMenu || Self.isCursorNearMenuBar() {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    continue
                }
                self.setExpansionState(hidden: false, alwaysHidden: false)
                return
            }
        }
    }

    /// Keeps closing tooltips that macOS 27 opens for the wrong status item (see `StrayTooltipSweeper`).
    /// The hosted check runs per sweep because the toggle's window may not be hosted yet right after setup.
    private func startStrayTooltipSweep() {
        strayTooltipTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let interval = Self.isCursorNearMenuBar() ? Self.strayTooltipFastInterval : Self.strayTooltipIdleInterval
                try? await Task.sleep(nanoseconds: interval)
                self?.sweepStrayTooltips()
            }
        }
    }

    private func sweepStrayTooltips() {
        guard !isForwardingPopupClick, !trackingMenu else { return }
        guard statusBar.isHostedMenuBar() else {
            return
        }
        let tooltips = StrayTooltipSweeper.onscreenTooltips()
        dismissedStrayTooltips.formIntersection(tooltips.map(\.windowNumber))
        guard !tooltips.isEmpty, permissions.accessibilityGranted else {
            return
        }
        let owners = Set(items.map(\.pid))
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // Cheap pass first: only read the owners' icons through Accessibility when a tooltip could be stray.
        let cursor = CursorGuard.currentCursorLocation()
        let candidates = StrayTooltipSweeper.strays(in: tooltips, statusItemOwners: owners, visibleItemFrames: [:], frontmostPID: frontmost, cursor: cursor, screens: DisplayGeometry.currentScreenBoundsCG())
            .filter { !dismissedStrayTooltips.contains($0.windowNumber) }
        guard !candidates.isEmpty else {
            return
        }
        let visible = Dictionary(grouping: HostedMenuBarReader.readVisibleEntries(of: Set(candidates.map(\.pid))), by: \.pid)
            .mapValues { $0.map(\.frame) }
        for stray in StrayTooltipSweeper.strays(in: candidates, statusItemOwners: owners, visibleItemFrames: visible, frontmostPID: frontmost, cursor: cursor, screens: DisplayGeometry.currentScreenBoundsCG()) {
            StrayTooltipSweeper.dismiss(pid: stray.pid)
            dismissedStrayTooltips.insert(stray.windowNumber)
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

        if statusBar.isHostedMenuBar() {
            let cursor = NSEvent.mouseLocation
            let anchor = statusBar.toggleScreenFrameAppKit(containing: cursor)
            menu.popUp(positioning: nil, at: CGPoint(x: cursor.x, y: (anchor?.minY ?? cursor.y) - 2), in: nil)
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        }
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
