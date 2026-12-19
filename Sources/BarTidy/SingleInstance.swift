import AppKit

/// Keeps BarTidy to one running copy: two instances would each add a toggle and fight over the same spacers.
@MainActor
enum SingleInstance {
    /// A copy that is quitting (relaunch after a spacing change, reinstall) gets this long to exit first.
    private static let handoffWait: TimeInterval = 2

    private static let pollInterval: TimeInterval = 0.1

    /// Another running BarTidy, if any, after giving a quitting one time to exit.
    /// - Returns: The other instance, or nil when this process is the only one.
    static func otherInstance() -> NSRunningApplication? {
        guard let bundleID = Bundle.main.bundleIdentifier else {
            return nil
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let deadline = Date().addingTimeInterval(handoffWait)
        while true {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ownPID && !$0.isTerminated }
            if others.isEmpty || Date() >= deadline {
                return others.first
            }
            RunLoop.current.run(until: Date().addingTimeInterval(pollInterval))
        }
    }

    /// Asks the running copy to show itself (it opens Settings on reopen), so launching again is never a no-op.
    /// - Parameter existing: The instance that keeps running.
    static func handOff(to existing: NSRunningApplication) {
        guard let url = existing.bundleURL else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
