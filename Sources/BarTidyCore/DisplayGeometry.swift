import Foundation
import AppKit
import CoreGraphics

/// Screen geometry shared by scanning, click forwarding, and hosted menu bar matching.
/// Secondary displays can sit at negative X or a different Y, so a main-screen rectangle
/// or a global `|y|` check is not enough.
public enum DisplayGeometry {
    /// Distance from a display's menu bar top edge that still counts as that bar.
    public static let menuBarBandTolerance: CGFloat = 12

    /// Converts an AppKit screen or window frame into CoreGraphics global coordinates.
    public static func cgRect(fromAppKit frame: CGRect, primaryMaxY: CGFloat) -> CGRect {
        CGRect(
            x: frame.minX,
            y: primaryMaxY - frame.maxY,
            width: frame.width,
            height: frame.height
        )
    }

    /// Live display bounds in CoreGraphics coordinates, origin at the top-left of the primary display.
    public static func currentScreenBoundsCG() -> [CGRect] {
        let screens = NSScreen.screens
        let primaryMaxY = screens.first?.frame.maxY ?? 900
        return screens.map { cgRect(fromAppKit: $0.frame, primaryMaxY: primaryMaxY) }
    }

    /// CoreGraphics bounds of the display that currently contains the cursor.
    public static func screenBoundsCGContainingCursor() -> CGRect? {
        screenBoundsCG(containingAppKit: NSEvent.mouseLocation) ?? currentScreenBoundsCG().first
    }

    /// CoreGraphics bounds of the display that contains an AppKit point.
    public static func screenBoundsCG(containingAppKit point: CGPoint) -> CGRect? {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else {
            return nil
        }
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 900
        return cgRect(fromAppKit: screen.frame, primaryMaxY: primaryMaxY)
    }

    /// True when `frame` sits in the menu bar band of `screenCG`.
    public static func isInMenuBarBand(
        _ frame: CGRect,
        screenCG: CGRect,
        tolerance: CGFloat = menuBarBandTolerance
    ) -> Bool {
        guard frame.width > 1, frame.height > 1 else { return false }
        let inBand = abs(frame.minY - screenCG.minY) <= tolerance
        let onScreenX = frame.midX >= screenCG.minX - 1 && frame.midX <= screenCG.maxX + 1
        return inBand && onScreenX
    }

    /// True when `frame` sits in the menu bar band of any attached display.
    public static func isInAnyMenuBarBand(
        _ frame: CGRect,
        screens: [CGRect],
        tolerance: CGFloat = menuBarBandTolerance
    ) -> Bool {
        screens.contains { isInMenuBarBand(frame, screenCG: $0, tolerance: tolerance) }
    }

    /// Display whose horizontal range and menu bar band contain `frame`.
    public static func screenContaining(_ frame: CGRect, screens: [CGRect]) -> CGRect? {
        screens.first { isInMenuBarBand(frame, screenCG: $0) }
            ?? screens.first { screen in
                frame.midX >= screen.minX && frame.midX <= screen.maxX
                    && abs(frame.minY - screen.minY) <= 40
            }
    }

    /// True when the item is outside every attached display.
    public static func isOffscreenOnAllScreens(_ frame: CGRect, screens: [CGRect]) -> Bool {
        guard !screens.isEmpty else { return true }
        return screens.allSatisfy { SectionClassifier.isOffscreen(frame: frame, screenBounds: $0) }
    }

    /// True when two hosted bar windows occupy the same display strip.
    public static func barsMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) < 1
            && abs(lhs.minY - rhs.minY) < 1
            && abs(lhs.width - rhs.width) < 1
            && abs(lhs.height - rhs.height) < 1
    }

    /// True when `item` belongs to `bar` in both X and Y.
    public static func itemBelongs(to bar: CGRect, item: CGRect) -> Bool {
        item.midX >= bar.minX && item.midX <= bar.maxX
            && abs(item.minY - bar.minY) <= menuBarBandTolerance
    }
}

/// A menu can briefly disappear while AppKit switches to a submenu or reopens on another display.
public struct MenuInteraction {
    public let pid: pid_t
    public let key: String
    public let slot: Int
    public private(set) var generation = UUID()
    private var protectedUntil: TimeInterval
    /// Per-display replica frames. Stored as an array so this stays valid on macOS 14,
    /// where `CGRect` is not `Hashable`.
    private var lastSeen: [(screen: CGRect, frame: CGRect, time: TimeInterval)] = []

    public init(pid: pid_t, key: String, slot: Int = 0, now: TimeInterval) {
        self.pid = pid
        self.key = key
        self.slot = slot
        protectedUntil = now + 1.5
    }

    public mutating func clicked(at point: CGPoint, replicas: [CGRect], now: TimeInterval) {
        guard replicas.contains(where: { $0.contains(point) }) else { return }
        generation = UUID()
        protectedUntil = now + 1.5
    }

    public mutating func refreshReplicas(_ frames: [CGRect], screens: [CGRect], now: TimeInterval) {
        lastSeen.removeAll { sighting in
            now - sighting.time > 2 || !screens.contains(sighting.screen)
        }
        for screen in screens {
            guard let frame = frames.first(where: { screen.contains(CGPoint(x: $0.midX, y: $0.midY)) }) else {
                continue
            }
            if let index = lastSeen.firstIndex(where: { $0.screen == screen }) {
                lastSeen[index] = (screen, frame, now)
            } else {
                lastSeen.append((screen, frame, now))
            }
        }
    }

    public mutating func clicked(at point: CGPoint, now: TimeInterval) {
        clicked(at: point, replicas: lastSeen.filter { now - $0.time <= 2 }.map(\.frame), now: now)
    }

    public func needsRevealAfterRestore(started: UUID?, observedPID: pid_t?, section: MenuBarSection?) -> Bool {
        guard generation != started, section != .shown else { return false }
        if let observedPID { return pid == observedPID }
        return section == nil
    }

    public func confirmsRestore(started: UUID?, ownerRunning: Bool, observedPID: pid_t?,
                                section: MenuBarSection?, destination: MenuBarSection) -> Bool {
        guard generation == started else { return false }
        return !ownerRunning || (observedPID == pid && section == destination)
    }

    public mutating func isActive(menuVisible: Bool?, now: TimeInterval) -> Bool {
        if menuVisible != false { protectedUntil = max(protectedUntil, now + 0.6) }
        return now < protectedUntil
    }
}

public struct ToggleClickGate {
    private var last: (time: TimeInterval, point: CGPoint)?
    public init() {}

    /// A CG event tap and AppKit can report the same mouse-down in different time units.
    /// Replica clicks can also arrive twice a few tens of milliseconds apart.
    public mutating func accept(timestamp: TimeInterval, point: CGPoint) -> Bool {
        if let last, abs(point.x - last.point.x) < 2, abs(point.y - last.point.y) < 2,
           abs(timestamp - last.time) < 0.08 {
            return false
        }
        last = (timestamp, point)
        return true
    }
}

public struct PopupReveal {
    public private(set) var key: String?
    public init() {}

    public func protectedKeys(watches: Set<String>) -> Set<String> {
        guard let key else { return watches }
        return watches.union([key])
    }

    public mutating func replace(with newKey: String?, watches: Set<String>) -> String? {
        let previous = key
        key = newKey
        guard let previous, previous != newKey, !watches.contains(previous) else { return nil }
        return previous
    }
}
