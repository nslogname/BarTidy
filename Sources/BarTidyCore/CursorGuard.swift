import Foundation
import CoreGraphics

/// Scoped guard that hides the cursor in the background, detaches physical mouse movement,
/// and unconditionally restores cursor position, association, and visibility on exit.
public enum CursorGuard {
    /// Captures current cursor location in CoreGraphics global coordinates (top-left origin).
    public static func currentCursorLocation() -> CGPoint? {
        CGEvent(source: nil)?.location
    }

    /// Executes `body` while the cursor is hidden and optionally detached from physical mouse motion,
    /// then warps back to the original location and restores visibility/association.
    public static func withProtectedCursor<T>(
        detachMouse: Bool = true,
        restoreDelayMicros: useconds_t = 12_000,
        _ body: () throws -> T
    ) rethrows -> T {
        let originalLocation = currentCursorLocation()
        _ = CGSBridge.shared.enableBackgroundCursorControl()

        let displayID = CGMainDisplayID()
        CGDisplayHideCursor(displayID)
        if detachMouse {
            CGAssociateMouseAndMouseCursorPosition(boolean_t(0))
        }

        defer {
            if restoreDelayMicros > 0 {
                usleep(restoreDelayMicros)
            }
            if let originalLocation {
                CGWarpMouseCursorPosition(originalLocation)
            }
            if detachMouse {
                CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
            }
            CGDisplayShowCursor(displayID)
        }

        return try body()
    }
}
