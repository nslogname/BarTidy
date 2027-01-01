import CoreGraphics
import Foundation

/// macOS 26: which app drew each status window hosted by Control Center.
///
/// The app is found by comparing the window's position with the icon positions all apps report. Those lag behind while
/// icons move, so an icon may seem to belong to its neighbor for a moment. A window never changes its app, though, so
/// a different finding only counts after it has held for a while.
public struct StatusWindowOwners {
    private struct Owner {
        let pid: pid_t
        var challenge: (pid: pid_t, since: Date)?
    }

    private static let challengeDuration: TimeInterval = 1

    private var owners: [CGWindowID: Owner] = [:]

    public init() {}

    /// - Parameters:
    ///   - found: App whose icon is where the window is, or nil when there is none, e.g. because the app is busy.
    ///   - isRunning: Whether an app is still running.
    /// - Returns: The app, or nil when it is not known.
    public mutating func owner(of windowID: CGWindowID, found: pid_t?, now: Date = Date(), isRunning: (pid_t) -> Bool) -> pid_t? {
        guard let known = owners[windowID], isRunning(known.pid) else {
            owners[windowID] = found.map { Owner(pid: $0) }
            return found
        }
        guard let found else { return known.pid }
        if found == known.pid {
            owners[windowID]?.challenge = nil
        } else if let challenge = known.challenge, challenge.pid == found {
            if now.timeIntervalSince(challenge.since) >= Self.challengeDuration {
                owners[windowID] = Owner(pid: found)
                return found
            }
        } else {
            owners[windowID]?.challenge = (found, now)
        }
        return known.pid
    }

    public mutating func keepOnly(_ windowIDs: Set<CGWindowID>) {
        owners = owners.filter { windowIDs.contains($0.key) }
    }
}
