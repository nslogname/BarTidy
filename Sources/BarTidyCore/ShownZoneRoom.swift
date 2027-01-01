import Foundation
import CoreGraphics

/// Estimates how many icons fit into the menu bar before macOS runs out of room.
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

    /// Whether hidden zones can open in the menu bar without macOS dropping icons.
    /// - Parameters:
    ///   - items: The latest scan. Collapsed icons keep the width they had when they were last visible.
    ///   - toggleFrame: Frame of the ••• toggle.
    ///   - hiddenSpacerFrame: Up to macOS 26: the spacer that ends where Shown begins. The scan leaves out Shown icons
    ///     that are covered by app menus, so the icons alone would suggest room where there is none.
    ///   - spacerWidth: Width of the opened spacers, which stand between the zones.
    ///   - leadingEdge: Where the room for icons starts.
    ///   - zones: The zones to open.
    public static func hiddenZoneFits(
        items: [MenuBarItemSnapshot],
        toggleFrame: CGRect?,
        hiddenSpacerFrame: CGRect? = nil,
        spacerWidth: CGFloat,
        leadingEdge: CGFloat,
        zones: Set<MenuBarSection> = [.hidden]
    ) -> Bool {
        let shown = items.filter { $0.currentSection == .shown }
        guard !shown.contains(where: \.isOffscreen) else {
            return false
        }
        guard let leftmost = (shown.map(\.frame.minX) + [toggleFrame?.minX, hiddenSpacerFrame?.maxX].compactMap { $0 }).min() else {
            return true
        }
        let needed = items.filter { zones.contains($0.currentSection) }.map(\.frame.width).reduce(spacerWidth, +)
        return needed <= leftmost - leadingEdge
    }
}
