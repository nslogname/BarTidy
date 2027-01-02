import AppKit
import BarTidyCore

/// 检查更新和新版本提示。
extension AppState {
    /// 谁发起的检查，决定结果显示在哪里。
    public enum UpdateCheckOrigin {
        /// 定时检查：••• 上的圆点和卡片。
        case background
        /// 设置页：就地显示。
        case settings
        /// 右键菜单或 ⌘U：更新窗口。
        case menu
    }

    public func checkForUpdates(from origin: UpdateCheckOrigin) async {
        if case .checking = updateState { return }
        updateState = .checking
        let result = await updateChecker.checkLatest(currentVersion: currentVersionString)
        nextUpdateCheck = UpdateReminder.nextCheck(after: Date(), succeeded: !result.isFailure)

        switch result {
        case .upToDate(let current):
            newRelease = nil
            updateState = .upToDate(current: current.description)
            log(.info, "检查更新：已是最新版本 v\(current.description)")
        case .updateAvailable(_, let release):
            newRelease = release
            updateState = .available(release)
            log(.info, "发现新版本：v\(release.version.description)（当前 v\(currentVersionString)）")
            if origin != .background {
                // 用户已经看到结果，不用再弹卡片。
                preferences.announcedUpdateVersion = release.version.description
            }
        case .failed(let message):
            // 定时检查失败时，已经查到的新版本仍然有效。
            updateState = origin == .background ? newRelease.map { .available($0) } ?? .error(message) : .error(message)
            log(.warning, "检查更新失败：\(message)")
        }
        refreshUpdateBadge()
        if origin == .menu {
            updateWindowController.present(result: result, appState: self)
        }
    }

    /// 随看门狗的定时器运行，睡眠唤醒后也会补查。
    func remindOfUpdates() {
        guard preferences.autoCheckForUpdates, Date() >= nextUpdateCheck else {
            showUpdateCardIfNeeded()
            return
        }
        Task {
            await checkForUpdates(from: .background)
            showUpdateCardIfNeeded()
        }
    }

    public func skipNewRelease() {
        preferences.skippedUpdateVersion = newRelease?.version.description
        refreshUpdateBadge()
        hideUpdateCard()
    }

    public func openUpdateWindow() {
        hideUpdateCard()
        guard let newRelease, let current = SemVer(currentVersionString) else { return }
        updateWindowController.present(result: .updateAvailable(current: current, release: newRelease), appState: self)
    }

    func hideUpdateCard() {
        updateCard?.dismiss()
        updateCard = nil
    }

    /// 要提示用户的新版本，用户跳过的不算。
    var hintedRelease: ReleaseInfo? {
        newRelease.flatMap { UpdateReminder.showsBadge(for: $0.version, preferences: preferences) ? $0 : nil }
    }

    private func refreshUpdateBadge() {
        statusBar.setUpdateBadge(shown: hintedRelease != nil)
    }

    /// 看不到 ••• 时（全屏、锁屏）先等着，也不打断正在进行的操作。
    private func showUpdateCardIfNeeded() {
        guard let newRelease, updateCard == nil, UpdateReminder.showsCard(for: newRelease.version, preferences: preferences),
              !isPopupBarVisible, !isReconciling, !isMenuBarDragActive, !isShowingPermissionGuide,
              let anchor = statusBar.visibleToggleFrame else { return }
        preferences.announcedUpdateVersion = newRelease.version.description
        let card = UpdateCardPanel(release: newRelease, appState: self)
        updateCard = card
        card.show(below: anchor)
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
}
