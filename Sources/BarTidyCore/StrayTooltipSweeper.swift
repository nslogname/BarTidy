import CoreGraphics
import Foundation

/// Closes status item tooltips that macOS 27 opens for the wrong item and then never closes.
///
/// While BarTidy folds items, resting the cursor on the « button (or near the toggle) can open the tooltip of
/// a folded app. That app never gets a mouse exit, so its tooltip stays on screen far from its own icon, even
/// after collapsing. A genuine status item tooltip opens at the
/// cursor, right below its icon. AppKit closes an app's tooltip on any mouse down, so one click posted only to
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

    /// Status item tooltips open right below the menu bar; anything lower belongs to a regular app window.
    private static let menuBarTooltipMaxTop: CGFloat = 48
    /// Misrouted tooltips can sit below the bar (observed at y≈56), so the cursor-aware check allows more room.
    private static let menuBarTooltipMaxBottom: CGFloat = 90

    /// How far from its own icon a genuine status item tooltip may start (it opens at the cursor).
    private static let tooltipIconSlack: CGFloat = 16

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
    /// - Returns: Tooltips right below the menu bar that do not start under one of their app's visible icons.
    public static func strays(
        in tooltips: [TooltipWindow],
        statusItemOwners: Set<pid_t>,
        visibleItemFrames: [pid_t: [CGRect]],
        frontmostPID: pid_t?,
        cursor: CGPoint? = nil,
        screens: [CGRect] = []
    ) -> [TooltipWindow] {
        tooltips.filter { tooltip in
            let screen = screens.first { $0.contains(CGPoint(x: tooltip.frame.midX, y: tooltip.frame.minY)) }
            guard screens.isEmpty || screen != nil else { return false }
            let top = tooltip.frame.minY - (screen?.minY ?? 0)
            guard top >= 0 else { return false }
            let icons = (visibleItemFrames[tooltip.pid] ?? []).filter { screen?.intersects($0) ?? true }
            let isUnderOwnIcon = icons.contains { icon in
                tooltip.frame.minX >= icon.minX - tooltipIconSlack && tooltip.frame.minX <= icon.maxX + tooltipIconSlack
            }
            // With a cursor position, a tooltip counts as genuine only while the cursor is over one of its owner's icons.
            let isHoveredOwnIcon = cursor.map { point in
                icons.contains { $0.insetBy(dx: -tooltipIconSlack, dy: -tooltipIconSlack).contains(point) }
            } ?? true
            return statusItemOwners.contains(tooltip.pid)
                && (!isUnderOwnIcon || !isHoveredOwnIcon)
                && tooltip.pid != frontmostPID
                && top <= (cursor == nil ? menuBarTooltipMaxTop : menuBarTooltipMaxBottom)
        }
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
