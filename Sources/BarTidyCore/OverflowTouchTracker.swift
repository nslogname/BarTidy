import CoreGraphics
import Foundation

/// Decides which apps stacked under « still need their pending tooltip cancelled.
///
/// The tooltip opens once the cursor rests, up to about 3s after it left «, even if Hidden collapsed and « is gone by
/// then. So the apps touched last are remembered instead of read from the current stack.
public struct OverflowTouchTracker: Sendable {
    /// How long after the last touch a tooltip may still open (3.0s after « disappeared was observed).
    private static let pendingWindow: TimeInterval = 5

    private static let clickInterval: TimeInterval = 0.3

    /// Whether « was on screen at the last reading.
    public private(set) var isStackShown = false

    /// Last stack seen, kept while « is gone: on the next expansion it is back there before it can be read again.
    private var lastStack: HostedMenuBarReader.OverflowStack?

    private var pendingPIDs: Set<pid_t> = []

    private var touchDate = Date.distantPast

    private var clickDate = Date.distantPast

    private var previousCursor: CGPoint?

    public init() {}

    /// Takes over a new reading of the stack.
    /// - Parameter stack: Icons under «, nil when « is not shown.
    public mutating func update(stack: HostedMenuBarReader.OverflowStack?) {
        isStackShown = stack != nil
        lastStack = stack ?? lastStack
    }

    /// Records a cursor sample.
    /// - Parameters:
    ///   - cursor: Cursor in global CoreGraphics coordinates.
    ///   - isExpanded: Whether a zone is expanded, so « may be back although the last reading missed it.
    ///   - now: Current time.
    public mutating func track(cursor: CGPoint, isExpanded: Bool, now: Date) {
        let start = previousCursor ?? cursor
        previousCursor = cursor
        guard isStackShown || isExpanded, let stack = lastStack,
              StrayTooltipSweeper.cursorCrossed(stack.frame, from: start, to: cursor) else {
            return
        }
        pendingPIDs = isPending(now: now) ? pendingPIDs.union(stack.pids) : stack.pids
        touchDate = now
    }

    /// Whether a tooltip may still open because of the last touch.
    /// - Parameter now: Current time.
    public func isPending(now: Date) -> Bool {
        now.timeIntervalSince(touchDate) < Self.pendingWindow
    }

    /// Apps to send a cancelling click now; empty between two rounds.
    /// - Parameter now: Current time.
    public mutating func takePIDsToCancel(now: Date) -> Set<pid_t> {
        guard isPending(now: now), now.timeIntervalSince(clickDate) >= Self.clickInterval else {
            return []
        }
        clickDate = now
        return pendingPIDs
    }
}
