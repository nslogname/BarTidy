import Foundation
import CoreGraphics

/// Up to macOS 26: moves one icon next to another while both may be offscreen, so a hidden icon can be brought out and
/// put back without opening its zone.
///
/// A ⌘-drag consists of events that name the window they belong to. When that window is named explicitly, the system does
/// not look at what is under the cursor, so a press and a release are enough and the icon need not be visible.
public enum StatusWindowMover {
    public struct StatusWindow: Equatable, Sendable {
        public let id: CGWindowID
        /// The process the window belongs to: the icon's app, or Control Center on macOS 26.
        public let pid: pid_t
        public let frame: CGRect

        public init(id: CGWindowID, pid: pid_t, frame: CGRect) {
            self.id = id
            self.pid = pid
            self.frame = frame
        }
    }

    public enum Side: Sendable {
        case left
        case right
    }

    public static let syntheticEventTag: Int64 = 0x4254_5357 // "BTSW"

    /// Menu bar windows start within this distance of the top edge; BarTidy's Popup Bar on the same layer sits below it.
    private static let menuBarBandTolerance: CGFloat = 12
    /// Two icons side by side may overlap or be apart by this much.
    private static let adjacencyTolerance: CGFloat = 3
    /// Outside every display, so the press hits nothing else.
    private static let pressPoint = CGPoint(x: 20_000, y: 20_000)
    /// Time between press and release; the drag needs a moment to start. On macOS 26 10 ms often was too short.
    private static let holdMicros: useconds_t = 60_000
    /// macOS 26: how far past the icon's width the release is; 5 to 6 points worked in every position tried.
    private static let releaseInset: CGFloat = 6
    private static let pollMicros: useconds_t = 10_000
    private static let pollCount = 30
    private static let maxAttempts = 2
    /// Undocumented event field holding the window an event belongs to.
    private static let windowIDField = CGEventField(rawValue: 0x33)

    /// Every status item window, left to right, offscreen ones included.
    public static func windows() -> [StatusWindow] {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == WindowMenuBarScanner.statusWindowLayer,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 1, abs(frame.minY) <= menuBarBandTolerance else {
                return nil
            }
            return StatusWindow(id: id, pid: pid, frame: frame)
        }.sorted { $0.frame.minX < $1.frame.minX }
    }

    /// The window at `frame`, as BarTidy's own windows have no usable window number on macOS 26.
    public static func window(at frame: CGRect?, in windows: [StatusWindow]) -> StatusWindow? {
        frame.flatMap { frame in windows.first { abs($0.frame.minX - frame.minX) <= 1 && abs($0.frame.width - frame.width) <= 1 } }
    }

    /// The window directly beside `window`.
    public static func neighbor(of window: StatusWindow, on side: Side, in windows: [StatusWindow]) -> StatusWindow? {
        windows.first { $0.id != window.id && isAdjacent(window.frame, to: $0.frame, on: side == .left ? .right : .left) }
    }

    /// Whether `frame` ends where `other` begins (`.left`), or the other way round (`.right`).
    static func isAdjacent(_ frame: CGRect, to other: CGRect, on side: Side) -> Bool {
        let gap = side == .left ? other.minX - frame.maxX : frame.minX - other.maxX
        return abs(gap) <= adjacencyTolerance
    }

    /// Moves a window directly beside another one. Blocks for about 0.1 s; the cursor ends up where it was.
    /// - Parameters:
    ///   - id: The icon's window.
    ///   - side: Side of `anchorID` the icon goes to.
    ///   - anchorID: Window to put the icon next to.
    /// - Returns: Whether the icon is there now.
    public static func place(_ id: CGWindowID, _ side: Side, of anchorID: CGWindowID) -> Bool {
        for attempt in 0..<maxAttempts {
            let all = windows()
            guard let window = all.first(where: { $0.id == id }), let anchor = all.first(where: { $0.id == anchorID }) else {
                return false
            }
            if isAdjacent(window.frame, to: anchor.frame, on: side) {
                return true
            }
            guard drag(window, to: anchor, side: side, expectsRoom: attempt.isMultiple(of: 2)) else { return false }
            for _ in 0..<pollCount {
                usleep(pollMicros)
                if let frame = CGSBridge.shared.screenRect(for: id), let anchorFrame = CGSBridge.shared.screenRect(for: anchorID),
                   isAdjacent(frame, to: anchorFrame, on: side) {
                    return true
                }
            }
        }
        return false
    }

    private static func drag(_ window: StatusWindow, to anchor: StatusWindow, side: Side, expectsRoom: Bool) -> Bool {
        let releasePoint = CGPoint(x: releaseX(for: window.frame, side, of: anchor.frame, expectsRoom: expectsRoom), y: anchor.frame.midY)
        guard let source = CGEventSource(stateID: .hidSystemState),
              let press = event(.leftMouseDown, at: pressPoint, in: window.id, of: window.pid, source: source),
              let release = event(.leftMouseUp, at: releasePoint, in: anchor.id, of: window.pid, source: source) else {
            return false
        }
        press.flags = .maskCommand
        release.flags = []
        return CursorGuard.withProtectedCursor {
            post(press, to: window.pid)
            usleep(holdMicros)
            post(release, to: window.pid)
            return true
        }
    }

    private static func releaseX(for frame: CGRect, _ side: Side, of anchor: CGRect, expectsRoom: Bool) -> CGFloat {
        let edge = side == .left ? anchor.minX : anchor.maxX
        if WindowMenuBarTraits.current.makesRoomBeforeRelease {
            // The bar mostly makes room for the icon before the release, which moves everything left of that edge by its
            // width. It does not always, for example for the leftmost icon, so the next attempt expects no room.
            return edge - (expectsRoom ? frame.width : 0) - releaseInset
        }
        return side == .left ? edge + 1 : edge - 1
    }

    private static func event(_ type: CGEventType, at point: CGPoint, in windowID: CGWindowID, of pid: pid_t, source: CGEventSource) -> CGEvent? {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else {
            return nil
        }
        event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        for field in [.mouseEventWindowUnderMousePointer, .mouseEventWindowUnderMousePointerThatCanHandleThisEvent, windowIDField] {
            field.map { event.setIntegerValueField($0, value: Int64(windowID)) }
        }
        return event
    }

    /// Measured on macOS 15: sent only to the process or only to the session, the events move nothing.
    private static func post(_ event: CGEvent, to pid: pid_t) {
        event.postToPid(pid)
        event.post(tap: .cgSessionEventTap)
    }
}
