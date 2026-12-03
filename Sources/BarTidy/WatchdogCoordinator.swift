import Foundation
import AppKit
import BarTidyCore

/// Watches macOS workspace lifecycle, display reconfigurations, and periodic reconciliations
/// to immediately detect and rescue status items that get trapped behind spacers after app restarts.
@MainActor
public final class WatchdogCoordinator {
    private var observers: [NSObjectProtocol] = []
    private var periodicTimer: Timer?
    private var pendingDebounceTask: Task<Void, Never>?

    public var onAppLaunched: ((_ ownerKey: String, _ displayName: String) -> Void)?
    public var onAppTerminated: ((_ ownerKey: String, _ displayName: String) -> Void)?
    public var onEnvironmentChanged: ((_ reason: String) -> Void)?
    public var onPeriodicTick: (() -> Void)?

    public init() {}

    public func start() {
        stop()

        let wsCenter = NSWorkspace.shared.notificationCenter
        let appCenter = NotificationCenter.default

        observers.append(
            wsCenter.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let ownerKey = app.bundleIdentifier ?? app.localizedName ?? "pid-\(app.processIdentifier)"
                let displayName = app.localizedName ?? ownerKey
                Task { @MainActor [weak self] in
                    self?.onAppLaunched?(ownerKey, displayName)
                    self?.scheduleFollowUpChecks(reason: "应用启动: \(displayName)")
                }
            }
        )

        observers.append(
            wsCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let ownerKey = app.bundleIdentifier ?? app.localizedName ?? "pid-\(app.processIdentifier)"
                let displayName = app.localizedName ?? ownerKey
                Task { @MainActor [weak self] in
                    self?.onAppTerminated?(ownerKey, displayName)
                }
            }
        )

        observers.append(
            wsCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.onEnvironmentChanged?("桌面 Space 切换")
                }
            }
        )

        observers.append(
            appCenter.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.onEnvironmentChanged?("显示器/分辨率变化")
                }
            }
        )

        // Lightweight periodic reconciliation every 6 seconds to catch delayed status item creation
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 6.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onPeriodicTick?()
            }
        }
    }

    public func stop() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let appCenter = NotificationCenter.default
        for token in observers {
            wsCenter.removeObserver(token)
            appCenter.removeObserver(token)
        }
        observers.removeAll()
        periodicTimer?.invalidate()
        periodicTimer = nil
        pendingDebounceTask?.cancel()
        pendingDebounceTask = nil
    }

    /// Many macOS menu bar apps create their NSStatusItem 0.5–2.5 seconds after launching.
    /// Run a gentle two-stage check so newly spawned items are rescued promptly without polling spam.
    private func scheduleFollowUpChecks(reason: String) {
        pendingDebounceTask?.cancel()
        pendingDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            self?.onEnvironmentChanged?(reason)

            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            self?.onEnvironmentChanged?("\(reason)（二次确认）")
        }
    }
}
