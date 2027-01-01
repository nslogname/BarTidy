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

    /// 在图标此刻的中心合成一次点击。
    /// - Parameter liveFrame: 取图标此刻的位置，两种菜单栏取法不同。
    /// - Returns: 没有辅助功能权限，或图标不在屏幕上时为 false。
    @discardableResult
    public func forwardClick(
        to item: MenuBarItemSnapshot,
        clickType: ForwardedClickType = .leftClick,
        screenBounds: CGRect,
        liveFrame: (MenuBarItemSnapshot) -> CGRect?
    ) -> Bool {
        guard PermissionManager.currentStatus().accessibilityGranted else {
            return false
        }

        guard let frame = liveFrame(item),
              !SectionClassifier.isOffscreen(frame: frame, screenBounds: screenBounds) else {
            return false
        }

        if item.isCoveredByMenus {
            // A click there would land on the front app's menus. Status items only support a plain press,
            // so right and Option-clicks become one too.
            return AccessibilityItems.press(itemOf: item.pid, at: frame)
        }

        let targetPoint = CGPoint(x: frame.midX, y: frame.midY)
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
