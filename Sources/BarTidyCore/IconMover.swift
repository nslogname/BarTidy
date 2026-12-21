import Foundation
import CoreGraphics

/// Result of attempting to move a menu bar item via simulated Cmd+Drag.
public enum IconMoveOutcome: Equatable, Sendable {
    case moved(newFrame: CGRect)
    case skippedUserInteracting
    case skippedImmovable
    case skippedOffscreen
    case missingAccessibilityPermission
    case failedToCreateEvents
    case failedDidNotMove(before: CGRect, after: CGRect)
}

/// Performs safe, guarded Cmd+Drag reordering of macOS menu bar items.
/// Emits authentic Command key `flagsChanged` events alongside stepped mouse drags
/// so AppKit, SwiftUI, Qt, and Electron status items reliably enter drag mode.
public final class IconMover: @unchecked Sendable {
    public static let syntheticEventTag: Int64 = 0x4254_4D56 // "BTMV"
    private static let commandKeyCode: CGKeyCode = 55

    public init() {}

    public func isUserCurrentlyInteracting() -> Bool {
        if CGEventSource.buttonState(.combinedSessionState, button: .left) { return true }
        if CGEventSource.buttonState(.combinedSessionState, button: .right) { return true }
        return false
    }

    /// Moves `item` from its current visible position to `destinationPoint` via Command+Drag.
    public func move(
        item: MenuBarItemSnapshot,
        to destinationPoint: CGPoint,
        screenBounds: CGRect
    ) -> IconMoveOutcome {
        guard PermissionManager.currentStatus().accessibilityGranted else {
            return .missingAccessibilityPermission
        }
        guard !item.isSystemImmovable else {
            return .skippedImmovable
        }
        guard !isUserCurrentlyInteracting() else {
            return .skippedUserInteracting
        }

        guard let liveFrame = MenuBarScanner.resolveLiveFrame(for: item, onScreen: screenBounds),
              !SectionClassifier.isOffscreen(frame: liveFrame, onScreen: screenBounds) else {
            return .skippedOffscreen
        }

        let startPoint = CGPoint(x: liveFrame.midX, y: liveFrame.midY)
        if abs(startPoint.x - destinationPoint.x) < 3.0 {
            return .moved(newFrame: liveFrame)
        }

        // Up to 2 attempts if the first fast drag did not register.
        for attempt in 0..<2 {
            let currentFrame = MenuBarScanner.resolveLiveFrame(for: item) ?? liveFrame
            let fromPt = CGPoint(x: currentFrame.midX, y: currentFrame.midY)
            if abs(fromPt.x - destinationPoint.x) < 3.0 {
                return .moved(newFrame: currentFrame)
            }

            let stepDelay: useconds_t = (attempt == 0) ? 14_000 : 22_000
            let ok = performCmdDrag(from: fromPt, to: destinationPoint, stepDelay: stepDelay)
            if !ok {
                return .failedToCreateEvents
            }

            usleep(45_000)
            let afterFrame = MenuBarScanner.resolveLiveFrame(for: item) ?? currentFrame
            if abs(afterFrame.midX - currentFrame.midX) >= 3.0 {
                return .moved(newFrame: afterFrame)
            }
        }

        let finalFrame = MenuBarScanner.resolveLiveFrame(for: item) ?? liveFrame
        return .failedDidNotMove(before: liveFrame, after: finalFrame)
    }

    private func performCmdDrag(from startPoint: CGPoint, to destinationPoint: CGPoint, stepDelay: useconds_t) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            return false
        }
        source.localEventsSuppressionInterval = 0.04

        return CursorGuard.withProtectedCursor(detachMouse: true, restoreDelayMicros: 12_000) {
            guard let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: Self.commandKeyCode, keyDown: true),
                  let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: Self.commandKeyCode, keyDown: false),
                  let mouseDown = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: startPoint, mouseButton: .left),
                  let mouseUp = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: destinationPoint, mouseButton: .left) else {
                return false
            }

            cmdDown.type = .flagsChanged
            cmdDown.flags = .maskCommand
            cmdDown.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)

            cmdUp.type = .flagsChanged
            cmdUp.flags = []
            cmdUp.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)

            mouseDown.flags = .maskCommand
            mouseDown.setIntegerValueField(.mouseEventClickState, value: 1)
            mouseDown.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)

            mouseUp.flags = .maskCommand
            mouseUp.setIntegerValueField(.mouseEventClickState, value: 1)
            mouseUp.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)

            // 1. Warp to icon center & press Command modifier
            CGWarpMouseCursorPosition(startPoint)
            usleep(10_000)
            cmdDown.post(tap: .cghidEventTap)
            usleep(14_000)

            // 2. Press left mouse down with Command held
            mouseDown.post(tap: .cghidEventTap)
            usleep(26_000)

            // 3. Smooth multi-step drag across menu bar
            let steps = 4
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let pt = CGPoint(
                    x: startPoint.x + (destinationPoint.x - startPoint.x) * t,
                    y: startPoint.y + (destinationPoint.y - startPoint.y) * t
                )
                if let drag = CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: pt, mouseButton: .left) {
                    drag.flags = .maskCommand
                    drag.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
                    drag.post(tap: .cghidEventTap)
                }
                usleep(stepDelay)
            }

            // 4. Release mouse, then release Command modifier
            usleep(16_000)
            mouseUp.post(tap: .cghidEventTap)
            usleep(14_000)
            cmdUp.post(tap: .cghidEventTap)
            return true
        }
    }
}
