import AppKit
import BarTidyCore

/// 扫描、归位与图标预览。
extension AppState {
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

    func captureIcons(of items: [MenuBarItemSnapshot]) async {
        for (key, icon) in await captureEngine.captureIcons(for: items) {
            itemIcons[key] = icon
        }
        if captureEngine.hasTimedOut {
            log(.warning, "系统截图服务没有响应，图标预览改用已保存的图标或应用图标")
        }
    }

    /// Updates the pictures of icons that are about to be hidden. macOS 27 does not draw hidden icons and macOS 26 refuses
    /// to capture them, so the Popup Bar would go on showing an old badge.
    func recaptureVisibleIcons(where isIncluded: (MenuBarItemSnapshot) -> Bool) async {
        guard permissions.screenRecordingGranted else { return }
        await captureIcons(of: backend.scan().filter { !$0.isOffscreen && isIncluded($0) })
    }
}
