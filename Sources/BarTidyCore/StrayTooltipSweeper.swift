import CoreGraphics
import Foundation

/// Closes status item tooltips that macOS 27 opens for the wrong item and then never closes.
///
/// Icons that do not fit are stacked under the « button. When the cursor crosses it, one of those apps gets a mouse
/// enter but never an exit, so its tooltip opens a second or more later wherever the cursor is by then, and stays.
/// Clicks posted until then should keep it from opening (see `OverflowTouchTracker`); the sweep closes any that open
/// anyway. A genuine status item tooltip opens at the cursor, right below its icon. AppKit closes an app's tooltip on any mouse down, so one click posted only to
/// that app, far outside every window, removes it without clicking anything.
public enum StrayTooltipSweeper {
    public struct TooltipWindow: Equatable, Sendable {
        public let windowNumber: CGWindowID
        public let pid: pid_t
        /// Frame in global CoreGraphics coordinates (origin top-left of the main display).
        public let frame: CGRect

        public init(windowNumber: CGWindowID, pid: pid_t, frame: CGRect) {
            self.windowNumber = windowNumber
            self.pid = pid
            self.frame = frame
        }
    }

    /// Window level AppKit tooltips use (observed on macOS 27; there is no named CGWindowLevelKey for it).
    private static let toolTipWindowLevel = 103

    /// Status item tooltips open right below the menu bar; anything lower may belong to a regular app window.
    private static let menuBarTooltipMaxTop: CGFloat = 48
    /// Misrouted tooltips can sit below the bar (observed at y≈56), so the cursor-aware check allows more room.
    private static let menuBarTooltipMaxBottom: CGFloat = 90

    /// How far from its own icon a genuine status item tooltip may start (it opens at the cursor).
    private static let tooltipIconSlack: CGFloat = 16

    /// Time a dismissed tooltip gets to fade out. One still open afterwards ignored the click, or was opened again
    /// in the same window.
    private static let dismissalRetryDelay: TimeInterval = 1

    /// Margin around the overflow stack that still counts as touching it.
    private static let overflowSlack: CGFloat = 4

    /// Far outside every display, so the posted click cannot land on any window.
    private static let offscreenPoint = CGPoint(x: -10_000, y: -10_000)

    /// Tooltip windows currently on screen.
    /// - Returns: Every on-screen window at the tooltip level.
    public static func onscreenTooltips() -> [TooltipWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap { info -> TooltipWindow? in
            guard (info[kCGWindowLayer as String] as? Int) == toolTipWindowLevel,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let windowID = CGWindowID(exactly: number),
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else {
                return nil
            }
            return TooltipWindow(windowNumber: windowID, pid: pid, frame: frame)
        }
    }

    /// Picks the tooltips that cannot belong to a status item under the cursor.
    /// - Parameters:
    ///   - tooltips: On-screen tooltip windows.
    ///   - statusItemOwners: Apps that own at least one status item.
    ///   - visibleItemFrames: Frames of the status items visible in the menu bar right now, per app.
    ///   - frontmostPID: The active app, whose tooltips usually come from its own windows.
    ///   - cursor: Cursor in the same coordinates, nil if unknown.
    ///   - windowOwners: Apps with an open window (see `windowOwners()`), nil if unknown. The tooltip of an app that
    ///     has none can only come from its status item, however far below the menu bar it opened.
    /// - Returns: Status item tooltips that do not belong to a visible icon under the cursor.
    public static func strays(
        in tooltips: [TooltipWindow],
        statusItemOwners: Set<pid_t>,
        visibleItemFrames: [pid_t: [CGRect]],
        frontmostPID: pid_t?,
        cursor: CGPoint? = nil,
        windowOwners: Set<pid_t>? = nil
    ) -> [TooltipWindow] {
        tooltips.filter { tooltip in
            let icons = visibleItemFrames[tooltip.pid] ?? []
            let isUnderOwnIcon = icons.contains { icon in
                tooltip.frame.minX >= icon.minX - tooltipIconSlack && tooltip.frame.minX <= icon.maxX + tooltipIconSlack
            }
            // With a cursor position, a tooltip counts as genuine only while the cursor is over one of its owner's icons.
            let isHoveredOwnIcon = cursor.map { point in
                icons.contains { $0.insetBy(dx: -tooltipIconSlack, dy: -tooltipIconSlack).contains(point) }
            } ?? true
            let hasNoWindow = windowOwners.map { !$0.contains(tooltip.pid) } ?? false
            return statusItemOwners.contains(tooltip.pid)
                && (!isUnderOwnIcon || !isHoveredOwnIcon)
                && tooltip.pid != frontmostPID
                && (hasNoWindow || tooltip.frame.minY <= (cursor == nil ? menuBarTooltipMaxTop : menuBarTooltipMaxBottom))
        }
    }

    /// Whether the cursor touched an area between two samples, however fast it moved.
    /// - Parameters:
    ///   - area: Frame of the overflow stack.
    ///   - start: Cursor at the previous sample.
    ///   - end: Cursor now, in the same coordinates.
    public static func cursorCrossed(_ area: CGRect, from start: CGPoint, to end: CGPoint) -> Bool {
        let path = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(start.x - end.x) + 1, height: abs(start.y - end.y) + 1
        )
        return path.intersects(area.insetBy(dx: -overflowSlack, dy: -overflowSlack))
    }

    /// Apps showing any window besides tooltips, including open menus and popovers. Hosted status items do not count.
    public static func windowOwners() -> Set<pid_t> {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(list.compactMap { info in
            (info[kCGWindowLayer as String] as? Int) == toolTipWindowLevel ? nil : info[kCGWindowOwnerPID as String] as? pid_t
        })
    }

    /// Whether a stray tooltip needs a click now.
    /// - Parameters:
    ///   - lastDismissal: When it was last clicked away, nil if never.
    ///   - now: Current time.
    public static func needsDismissal(lastDismissal: Date?, now: Date) -> Bool {
        lastDismissal.map { now.timeIntervalSince($0) >= dismissalRetryDelay } ?? true
    }

    /// Closes `pid`'s tooltip with a mouse down/up delivered only to that app, outside all windows.
    /// - Parameter pid: Owner of the stray tooltip.
    public static func dismiss(pid: pid_t) {
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: offscreenPoint, mouseButton: .left)?
                .postToPid(pid)
        }
    }
}
