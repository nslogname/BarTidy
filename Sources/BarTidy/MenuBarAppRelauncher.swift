import AppKit
import BarTidyCore

/// Relaunches the apps that own menu bar items so they re-read the status item spacing,
/// which each app only reads at launch. Apps are asked to quit normally and are never force-quit.
@MainActor
enum MenuBarAppRelauncher {
    private static let quitTimeout: Duration = .seconds(5)

    private static let pollInterval: Duration = .milliseconds(100)

    private static let selfRelaunchDelaySeconds = 1

    /// Third-party apps owning at least one of `items`. Apple's own items are drawn by system
    /// agents that are not affected by the spacing keys, so they are left alone.
    static func candidates(owning items: [MenuBarItemSnapshot]) -> [NSRunningApplication] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var seen = Set<pid_t>()
        return items.compactMap { item -> NSRunningApplication? in
            guard item.pid != ownPID, seen.insert(item.pid).inserted,
                  let app = NSRunningApplication(processIdentifier: item.pid),
                  app.bundleURL != nil,
                  !(app.bundleIdentifier ?? "").hasPrefix("com.apple.") else {
                return nil
            }
            return app
        }
    }

    /// Quits each app, waits for it to exit, then opens it again in the background.
    /// - Returns: Names of the apps that did not quit or could not be reopened.
    static func relaunch(_ apps: [NSRunningApplication]) async -> [String] {
        var failed: [String] = []
        for app in apps {
            let name = app.localizedName ?? app.bundleIdentifier ?? "\(app.processIdentifier)"
            guard let url = app.bundleURL, await quit(app) else {
                failed.append(name)
                continue
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            } catch {
                failed.append(name)
            }
        }
        return failed
    }

    /// Starts a detached shell that reopens BarTidy after it has quit, then quits.
    /// - Returns: False when BarTidy is not running from an app bundle or the shell could not start.
    @discardableResult
    static func relaunchSelf() -> Bool {
        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else {
            return false
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep \(selfRelaunchDelaySeconds); /usr/bin/open \"$0\"", bundleURL.path]
        do {
            try process.run()
        } catch {
            return false
        }
        NSApp.terminate(nil)
        return true
    }

    private static func quit(_ app: NSRunningApplication) async -> Bool {
        guard app.terminate() else {
            return app.isTerminated
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: quitTimeout)
        while !app.isTerminated && clock.now < deadline {
            try? await Task.sleep(for: pollInterval)
        }
        return app.isTerminated
    }
}
