import CoreGraphics
import Foundation

/// Finds menus and popovers that status items have open, so auto-collapse does not close them along with their icon.
public enum StatusItemPopups {
    public struct Window: Equatable, Sendable {
        public let windowNumber: CGWindowID
        public let pid: pid_t
        public let layer: Int
        /// Frame in global CoreGraphics coordinates (origin top-left of the main display).
        public let frame: CGRect

        public init(windowNumber: CGWindowID, pid: pid_t, layer: Int, frame: CGRect) {
            self.windowNumber = windowNumber
            self.pid = pid
            self.layer = layer
            self.frame = frame
        }
    }

    private static let menuWindowLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))

    /// Where a popover's top edge may be, measured from the top of its display. Overlays covering the menu bar start above.
    private static let topRange: ClosedRange<CGFloat> = 10...48

    /// Status items and the 1pt helper windows some apps keep under their icon are smaller.
    private static let minimumHeight: CGFloat = 40

    /// A menu with a single item is 32pt high on macOS 15, which draws no invisible margins around it.
    private static let minimumMenuHeight: CGFloat = 20

    /// Every window currently on screen.
    public static func onscreenWindows() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info -> Window? in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let windowID = CGWindowID(exactly: number),
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else {
                return nil
            }
            return Window(windowNumber: windowID, pid: pid, layer: layer, frame: frame)
        }
    }

    /// Picks the windows that look like a status item's menu or popover.
    /// - Parameters:
    ///   - windows: On-screen windows.
    ///   - displays: Display bounds in the same coordinates.
    ///   - ignored: Windows that were already open when the zone expanded, such as permanent overlays.
    /// - Returns: Menus, wherever they are, because their windows have wide invisible margins on macOS 27 (observed at
    ///   y=-41), and other floating windows that start right below a menu bar. Tooltips and normal app windows are left out.
    public static func popups(in windows: [Window], displays: [CGRect], ignoring ignored: Set<CGWindowID>) -> [Window] {
        windows.filter { window in
            window.layer > 0
                && window.layer != StrayTooltipSweeper.toolTipWindowLevel
                && window.frame.height >= (window.layer == menuWindowLevel ? minimumMenuHeight : minimumHeight)
                && !ignored.contains(window.windowNumber)
                && (window.layer == menuWindowLevel || displays.contains { display in
                    display.contains(CGPoint(x: window.frame.midX, y: window.frame.minY))
                        && topRange.contains(window.frame.minY - display.minY)
                })
        }
    }
}
