import Foundation
import AppKit
import SwiftUI
import BarTidyCore

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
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
    }

    public func applicationWillTerminate(_ notification: Notification) {
        // Always reset spacer lengths so zero icons remain pushed offscreen after BarTidy quits.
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
}
