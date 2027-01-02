import Foundation
import AppKit
import SwiftUI
import BarTidyCore

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let toggleVisibilityCheckDelay: UInt64 = 2_000_000_000
    private static let settingsSize = NSSize(width: 900, height: 640)
    private let appState = AppState()
    private var settingsWindow: NSWindow?
    /// 窗口关闭后就释放，再次打开时放回原来的位置。
    private var settingsFrame: NSRect?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Pure menu bar utility by default (no Dock icon unless settings window is open).
        NSApp.setActivationPolicy(.accessory)
        installKeyboardShortcuts()

        appState.bootstrap { [weak self] in
            self?.openSettingsWindow()
        }

        // Go straight to the permission guide while a permission is missing.
        appState.updatePermissionGuide()
        if appState.isShowingPermissionGuide {
            openSettingsWindow()
        }
        scheduleToggleVisibilityCheck()
    }

    /// Re-launching from Finder/Launchpad while running opens Settings, so the app always responds
    /// even when the toggle is not visible in the menu bar.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsWindow()
        return false
    }

    public func applicationWillTerminate(_ notification: Notification) {
        // Always reset spacer lengths so zero icons remain pushed offscreen after BarTidy quits.
        appState.shutdown()
    }

    public func openSettingsWindow() {
        appState.updatePermissionGuide()
        if let existing = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: SettingsRootView(appState: appState))
        // 标题、搜索框和按钮由各个页面提供，显示在窗口的工具栏里。
        hosting.sceneBridgingOptions = .all
        hosting.sizingOptions = .minSize
        // 窗口创建时会取控制器的标题，偶尔晚于页面写入的标题；不设就会显示「Untitled」。
        hosting.title = SettingsRootView.initialTitle(for: appState)
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.setContentSize(Self.settingsSize)
        if let settingsFrame {
            window.setFrame(settingsFrame, display: false)
        } else {
            window.center()
            fitToScreen(window)
        }
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// 屏幕较矮时缩短窗口，底部的「确定应用」不会被程序坞挡住。
    private func fitToScreen(_ window: NSWindow) {
        guard let area = (window.screen ?? .main)?.visibleFrame, !area.contains(window.frame) else { return }
        window.setFrame(window.frame.intersection(area), display: false)
    }

    public func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        settingsFrame = window.frame
        settingsWindow = nil
    }

    /// Shortcuts only work in BarTidy's windows through a main menu, which macOS does not create or show for an
    /// accessory app. Besides ⌘W, they match the right-click menu of •••.
    private func installKeyboardShortcuts() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "Self-Heal", action: #selector(rescueNow), keyEquivalent: "r").target = self
        menu.addItem(withTitle: "Check for Updates", action: #selector(checkForUpdates), keyEquivalent: "u").target = self
        menu.addItem(withTitle: "Settings", action: #selector(showSettings), keyEquivalent: ",").target = self
        let appItem = NSMenuItem()
        appItem.submenu = menu
        let mainMenu = NSMenu()
        mainMenu.addItem(appItem)
        NSApp.mainMenu = mainMenu
    }

    @objc private func rescueNow() {
        // The Self-Heal button is disabled during this time as well.
        guard !appState.isReconciling else { return }
        Task { await appState.rescueAllIconsNow() }
    }

    @objc private func checkForUpdates() {
        Task { await appState.checkForUpdates(from: .menu) }
    }

    @objc private func showSettings() {
        openSettingsWindow()
    }

    /// Once the menu bar has settled after launch, falls back to the Settings window (with an explanation)
    /// if the ••• toggle cannot be seen, so the app never looks unresponsive.
    private func scheduleToggleVisibilityCheck() {
        Task { @MainActor [weak self] in
            // 锁屏时启动，••• 一定看不见，等解锁后再检查。
            await ScreenSession.waitUntilInUse(settleDelay: Self.toggleVisibilityCheckDelay)
            guard let guideStates = self?.appState.$isShowingPermissionGuide.values else { return }
            // An alert would cover the permission guide.
            for await isShowingGuide in guideStates where !isShowingGuide { break }
            guard let self, !self.appState.statusBar.isToggleVisibleToUser() else { return }
            self.appState.log(.warning, "菜单栏图标不可见，已打开设置窗口")
            self.openSettingsWindow()
            guard let window = self.settingsWindow else { return }
            let alert = NSAlert()
            alert.messageText = self.appState.t(.toggleInvisibleTitle)
            alert.informativeText = self.appState.t(.toggleInvisibleDetail)
            alert.beginSheetModal(for: window, completionHandler: nil)
        }
    }
}
