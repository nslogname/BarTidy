import Foundation
import CoreGraphics

public enum ForwardedClickType: Sendable {
    case leftClick
    case rightClick
    case optionLeftClick
}

/// Forwards clicks from the Popup Bar (or Quick Actions) onto the real menu bar status item
/// while keeping the user's cursor visually stationary (mirrors the 10-12ms hide/warp/restore pattern).
public final class ClickForwarder: @unchecked Sendable {
    public static let syntheticClickTag: Int64 = 0x4254_434B // "BTCK"

    /// Known apps whose status items require extra settling delay after cursor warp.
    private static let slowResponderBundleIDs: Set<String> = [
        "com.1password.1password",
        "com.setapp.DesktopClient.SetappLauncher",
        "com.DigiDNA.iMazing2Mac.Mini"
    ]

    public init() {}

    /// Synthesizes a click at the live center of `item`.
    /// Returns false if Accessibility permission is missing or the item is off-screen.
    @discardableResult
    public func forwardClick(
        to item: MenuBarItemSnapshot,
        clickType: ForwardedClickType = .leftClick,
        screenBounds: CGRect
    ) -> Bool {
        guard PermissionManager.currentStatus().accessibilityGranted else {
            return false
        }

        guard let liveFrame = MenuBarScanner.resolveLiveFrame(for: item),
              !SectionClassifier.isOffscreen(frame: liveFrame, screenBounds: screenBounds) else {
            return false
        }

        if item.isCoveredByMenus {
            // A click there would land on the front app's menus. Status items only support a plain press,
            // so right and Option-clicks become one too.
            return HostedMenuBarReader.pressItem(of: item.pid, at: liveFrame)
        }

        let targetPoint = CGPoint(x: liveFrame.midX, y: liveFrame.midY)
        let isSlowApp = item.bundleIdentifier.map { Self.slowResponderBundleIDs.contains($0) } ?? false

        guard let source = CGEventSource(stateID: .hidSystemState) else {
            return false
        }

        let (downType, upType, button, flags): (CGEventType, CGEventType, CGMouseButton, CGEventFlags) = {
            switch clickType {
            case .leftClick:
                return (.leftMouseDown, .leftMouseUp, .left, [])
            case .rightClick:
                return (.rightMouseDown, .rightMouseUp, .right, [])
            case .optionLeftClick:
                return (.leftMouseDown, .leftMouseUp, .left, .maskAlternate)
            }
        }()

        return CursorGuard.withProtectedCursor(
            detachMouse: true,
            restoreDelayMicros: isSlowApp ? 25_000 : 12_000
        ) {
            guard let down = CGEvent(
                mouseEventSource: source,
                mouseType: downType,
                mouseCursorPosition: targetPoint,
                mouseButton: button
            ),
            let up = CGEvent(
                mouseEventSource: source,
                mouseType: upType,
                mouseCursorPosition: targetPoint,
                mouseButton: button
            ) else {
                return false
            }

            down.flags = flags
            up.flags = flags
            down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticClickTag)
            up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticClickTag)

            CGWarpMouseCursorPosition(targetPoint)
            usleep(isSlowApp ? 20_000 : 8_000)
            down.post(tap: .cghidEventTap)
            usleep(isSlowApp ? 25_000 : 10_000)
            up.post(tap: .cghidEventTap)
            return true
        }
    }
}
