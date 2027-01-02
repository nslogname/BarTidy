import AppKit
import BarTidyCore

/// 右键点击 ••• 时的菜单。
extension AppState {
    /// Distance (pt) from the menu bar to the first item of the right-click menu. AppKit draws 5pt of menu above that
    /// item, and a menu that touches the bar has its first item folded away.
    private static let contextMenuGap: CGFloat = 6

    func presentContextMenu(from button: NSStatusBarButton, onOpenSettings: @escaping () -> Void) {
        hideUpdateCard()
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
            await state.checkForUpdates(from: .menu)
        }
    }

    @objc func quitApp() {
        NSApp.terminate(nil)
    }
}
