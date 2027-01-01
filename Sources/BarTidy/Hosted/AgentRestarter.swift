import AppKit
import BarTidyCore

/// macOS 27：MenuBarAgent 只在启动时读取保存的位置，改写之后要重启它才会生效。
@MainActor
final class AgentRestarter {
    /// 两次重启的最短间隔，避免连续归位时菜单栏不停闪烁。
    private static let cooldown: TimeInterval = 8

    private unowned let context: any MenuBarContext
    private var lastRestart: Date?

    init(context: any MenuBarContext) {
        self.context = context
    }

    func restart(ignoringCooldown: Bool = false) async {
        if !ignoringCooldown, let lastRestart, Date().timeIntervalSince(lastRestart) < Self.cooldown {
            context.log(.warning, "系统菜单栏代理刚刚重启过，新布局将在下次重启代理后生效")
            return
        }
        lastRestart = Date()
        // 有进度文字时，布局管理不显示「应用」按钮，所以重启完要恢复原样。
        let previousProgressText = context.applyProgressText
        context.applyProgressText = context.t(.progressPreparing)
        let focusTask = keepWindowInFrontOnce()
        defer {
            focusTask?.cancel()
            context.applyProgressText = previousProgressText
        }
        if await HostedMenuBarReader.restartMenuBarAgent() {
            context.log(.info, "已重启系统菜单栏代理，新布局生效")
        } else {
            context.log(.warning, "重启系统菜单栏代理失败，新布局需要注销后重新登录才会生效")
        }
    }

    /// 代理重启时，系统会激活别的应用，BarTidy 的窗口就被挡住了。只在第一次时把窗口带回来，之后的切换是用户自己做的。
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
}
