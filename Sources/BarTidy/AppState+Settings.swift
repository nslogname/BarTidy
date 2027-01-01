import AppKit
import ServiceManagement
import BarTidyCore

/// 设置页和权限引导用到的操作。
extension AppState {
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
}
