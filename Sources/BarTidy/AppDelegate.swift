import Foundation
import AppKit
import SwiftUI
import BarTidyCore

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let toggleVisibilityCheckDelay: UInt64 = 2_000_000_000
    private let appState = AppState()
    private var settingsWindow: NSWindow?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Pure menu bar utility by default (no Dock icon unless settings window is open).
        NSApp.setActivationPolicy(.accessory)

        appState.onLanguageChanged = { [weak self] lang in
            self?.settingsWindow?.title = L10n.text(.windowTitle, lang: lang)
        }
        appState.bootstrap { [weak self] in
            self?.openSettingsWindow()
        }

        // On first launch without Accessibility permission, open the settings window so the user sees guidance.
        if !PermissionManager.currentStatus().accessibilityGranted {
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
        // Keep Hidden spacers collapsed through quit so a relaunch does not flash every hidden icon.
        appState.shutdown()
    }

    public func openSettingsWindow() {
        if let existing = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: SettingsRootView(appState: appState))
        let window = NSWindow(contentViewController: hosting)
        window.title = appState.t(.windowTitle)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 780, height: 560))
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Once the menu bar has settled after launch, falls back to the Settings window (with an explanation)
    /// if the ••• toggle cannot be seen, so the app never looks unresponsive.
    private func scheduleToggleVisibilityCheck() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.toggleVisibilityCheckDelay)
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
