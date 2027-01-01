import BarTidyCore

/// macOS 27.3：更改「系统与App保护覆盖」图标的显示方式。选择隐藏时，在后台反复移除它。
@MainActor
final class ProtectionIndicatorControl: ProtectionIndicatorControlling {
    private static let checkInterval: UInt64 = 2_000_000_000
    /// 连续移除几次后图标还在，就算失败。
    private static let maxAttempts = 3
    /// 失败后等久一点，以免系统更新让它失效后仍不停写入。
    private static let retryDelay: UInt64 = 60_000_000_000

    private unowned let context: any MenuBarContext
    private var watchTask: Task<Void, Never>?

    init(context: any MenuBarContext) {
        self.context = context
    }

    var style: ProtectionIndicatorStyle {
        ProtectionIndicator.style(
            hidesIcon: context.preferences.hidesProtectionIndicator,
            isPillAllowed: ProtectionIndicator.isPillAllowed()
        )
    }

    func change(to style: ProtectionIndicatorStyle) async {
        if style != .pill, await !requestListAccess() {
            context.log(.warning, "没有控制中心设置的访问权限，无法更改「系统与App保护覆盖」图标")
            return
        }
        watchTask?.cancel()
        // 正在进行的移除会再次藏起图标，等它结束。
        await watchTask?.value
        context.preferences.hidesProtectionIndicator = style == .hidden
        let isSaved = await Task.detached { () -> Bool in
            if style != .hidden { ProtectionIndicator.restoreIcon() }
            return ProtectionIndicator.setPillAllowed(style == .pill)
        }.value
        start()
        let title = style.localizedTitle(lang: .zhHans)
        context.log(isSaved ? .info : .warning, isSaved ? "「系统与App保护覆盖」已设为：\(title)" : "「系统与App保护覆盖」未能完全设为：\(title)")
    }

    /// 登录、唤醒或 MenuBarAgent 重启之后，系统会重新显示图标，所以要一直检查。没有选择隐藏时不运行。
    func start() {
        watchTask?.cancel()
        guard context.preferences.hidesProtectionIndicator else { return }
        watchTask = Task { [weak self] in
            var attempts = 0
            while !Task.isCancelled {
                guard let self else { return }
                var delay = Self.checkInterval
                if self.context.permissions.accessibilityGranted {
                    let isRemoved = await Self.removeIfDrawn()
                    attempts = isRemoved == nil ? 0 : attempts + 1
                    if isRemoved == true, attempts == 1 {
                        self.context.log(.healed, "已隐藏「系统与App保护覆盖」图标")
                    } else if isRemoved == false || attempts >= Self.maxAttempts {
                        attempts = 0
                        self.context.log(.warning, "无法隐藏「系统与App保护覆盖」图标，1 分钟后重试")
                        delay = Self.retryDelay
                    }
                }
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    func stop() {
        watchTask?.cancel()
    }

    private func requestListAccess() async -> Bool {
        let canEdit = { await Task.detached { ProtectionIndicator.canEditList() }.value }
        if await canEdit() { return true }
        let isChosen = FolderAccess.request(
            ProtectionIndicator.settingsFolder, message: context.t(.protectionAccessMessage), prompt: context.t(.protectionAccessAllow)
        )
        return isChosen ? await canEdit() : false
    }

    /// - Returns: 图标没有显示时为 nil，否则为是否移除成功。
    private static func removeIfDrawn() async -> Bool? {
        await Task.detached(priority: .utility) { () -> Bool? in
            guard HostedMenuBarReader.isIconDrawn(bundleID: ProtectionIndicator.bundleID) else { return nil }
            return ProtectionIndicator.removeIcon()
        }.value
    }
}
