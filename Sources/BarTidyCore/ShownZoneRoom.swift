import Foundation
import CoreGraphics

/// Estimates how many more icons fit into the Shown zone before macOS runs out of menu bar.
public enum ShownZoneRoom {
    /// - Parameters:
    ///   - items: The latest scan.
    ///   - draftShown: Persistence keys of the Shown strip, including changes not applied yet.
    ///   - toggleFrame: Frame of the ••• toggle, which sits in the Shown zone too.
    ///   - leadingEdge: Where the room for icons starts: the right edge of the notch or of the app menus.
    /// - Returns: The number of icons of typical width that still fit, or nil when no Shown icon is visible.
    public static func remainingIcons(
        items: [MenuBarItemSnapshot],
        draftShown: [String],
        toggleFrame: CGRect?,
        leadingEdge: CGFloat
    ) -> Int? {
        let visible = items.filter { $0.currentSection == .shown && !$0.isOffscreen }
        let widths = visible.filter { !$0.isSystemImmovable && !$0.isGap }.map(\.frame.width).sorted()
        guard let leftmost = (visible.map(\.frame.minX) + [toggleFrame?.minX].compactMap { $0 }).min(), !widths.isEmpty else {
            return nil
        }
        let typicalWidth = widths[widths.count / 2]
        let wanted = Set(draftShown)
        let drawn = Set(visible.map(\.id))
        let added = items.filter { wanted.contains($0.id) && !drawn.contains($0.id) }.map(\.frame.width).reduce(0, +)
        let removed = visible.filter { !wanted.contains($0.id) }.map(\.frame.width).reduce(0, +)
        return max(0, Int((leftmost - leadingEdge - added + removed) / typicalWidth))
    }
}
