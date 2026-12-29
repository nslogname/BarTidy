import Foundation
import CoreGraphics

/// Pure geometric classifier for determining which section a status item currently inhabits
/// and calculating safe Cmd+Drag drop coordinates for moving items across sentinel spacers.
public enum SectionClassifier {
    /// Distance (pt) from a spacer edge used for cross-section drops; must stay below half the narrowest item width.
    private static let spacerEdgeInset: CGFloat = 2.0

    /// Determine whether an item's frame lies outside the visible horizontal range of the display.
    public static func isOffscreen(frame: CGRect, screenBounds: CGRect) -> Bool {
        if frame.width <= 0 || frame.height <= 0 {
            return true
        }
        return frame.maxX <= screenBounds.minX + 1.0 || frame.minX >= screenBounds.maxX - 1.0
    }

    /// Validates that sentinel spacers have settled into a consistent right-to-left order:
    /// `[alwaysHiddenSpacer] <= [hiddenSpacer]`.
    /// Note: `toggleItem` (•••) may be freely positioned anywhere inside the Shown section (e.g. next to Wi-Fi).
    public static func isGeometryConsistent(_ geometry: SpacerGeometry) -> Bool {
        guard let hidden = geometry.hiddenSpacerFrame else {
            return false
        }
        if let always = geometry.alwaysHiddenSpacerFrame, always.minX > hidden.minX + 6.0 {
            return false
        }
        return true
    }

    /// Whether the spacers' frames have caught up with the last expand or collapse. On macOS 26 a spacer reports its new
    /// width at once but its new position about 0.1 s later, and until then every icon seems to be in the wrong zone.
    /// The toggle does not move, so a settled spacer ends left of it, at most one screen away while its zone is open.
    public static func hasSettled(_ geometry: SpacerGeometry) -> Bool {
        guard let toggle = geometry.toggleFrame, let hidden = geometry.hiddenSpacerFrame else {
            return true
        }
        let farLeft = toggle.minX - geometry.screenBounds.width
        // The right edge of the hidden spacer is where Shown begins, so it is on screen in either state.
        guard hidden.maxX <= toggle.minX + 6.0, hidden.maxX > farLeft else {
            return false
        }
        guard let always = geometry.alwaysHiddenSpacerFrame else {
            return true
        }
        return always.maxX <= hidden.minX + 6.0 && (!geometry.isAlwaysHiddenExpanded || always.maxX > farLeft)
    }

    /// Classify a status item into Shown / Hidden / AlwaysHidden based on sentinel spacer positions.
    public static func classify(itemFrame: CGRect, geometry: SpacerGeometry) -> MenuBarSection {
        let midX = itemFrame.midX

        if let hiddenSpacer = geometry.hiddenSpacerFrame {
            // Anything at or to the right of the hidden spacer's right edge is strictly Shown.
            if midX >= hiddenSpacer.maxX - 2.0 {
                return .shown
            }
            // Item is to the left of the hidden spacer.
            if let alwaysSpacer = geometry.alwaysHiddenSpacerFrame,
               alwaysSpacer.minX <= hiddenSpacer.minX + 4.0 {
                // Only classify as AlwaysHidden if item is strictly left of alwaysHiddenSpacer's right edge.
                if midX < alwaysSpacer.maxX - 2.0 {
                    return .alwaysHidden
                }
            }
            return .hidden
        }

        if let toggle = geometry.toggleFrame {
            return midX >= toggle.minX ? .shown : .hidden
        }

        return .shown
    }

    /// macOS 27+ classification of an item that is currently visible. A collapsed spacer overflows into the
    /// system « menu together with everything to its left, so its own frame is stale and must not be used:
    /// anything visible while Hidden is collapsed is Shown, and nothing visible can be Always Hidden while
    /// that zone is collapsed.
    public static func classifyHosted(itemFrame: CGRect, geometry: SpacerGeometry) -> MenuBarSection {
        guard geometry.isHiddenExpanded else {
            return .shown
        }
        let section = classify(itemFrame: itemFrame, geometry: geometry)
        if section == .alwaysHidden && !geometry.isAlwaysHiddenExpanded {
            return .hidden
        }
        return section
    }

    /// Compute the target drop point (in CoreGraphics global coordinates, origin top-left)
    /// when moving an item into `destination` while all spacers are temporarily expanded.
    ///
    /// Critical macOS Cmd+Drag rule: dropping between adjacent status items A (left) and B (right)
    /// requires `A.midX < dropX < B.midX` (ideally right near `B.minX - 2` when A and B touch).
    public static func dropPoint(
        for destination: MenuBarSection,
        geometry: SpacerGeometry,
        menuBarMidY: CGFloat? = nil
    ) -> CGPoint? {
        guard let hiddenSpacer = geometry.hiddenSpacerFrame else {
            return nil
        }
        let y = menuBarMidY ?? hiddenSpacer.midY

        // Items sit flush against the spacers, so the drop must stay within `spacerEdgeInset` of the spacer edge:
        // any deeper and it crosses the flush neighbor's midX, landing one slot too far (e.g. second-to-last).
        switch destination {
        case .shown:
            // Leftmost slot of Shown: right of hiddenSpacer.midX, left of the first Shown item's midX.
            return CGPoint(x: hiddenSpacer.maxX + spacerEdgeInset, y: y)

        case .hidden:
            if let alwaysSpacer = geometry.alwaysHiddenSpacerFrame,
               alwaysSpacer.minX < hiddenSpacer.minX {
                let gap = hiddenSpacer.minX - alwaysSpacer.maxX
                if gap >= 8 {
                    // Rightmost slot of Hidden: right of the last Hidden item's midX, left of hiddenSpacer.midX.
                    return CGPoint(x: hiddenSpacer.minX - spacerEdgeInset, y: y)
                }
                // Spacers are touching: never jump past alwaysSpacer.midX.
                let safeMin = alwaysSpacer.midX + 4.0
                let safeMax = hiddenSpacer.minX - 1.0
                let x = safeMax >= safeMin ? (safeMin + safeMax) / 2.0 : alwaysSpacer.maxX
                return CGPoint(x: x, y: y)
            }
            return CGPoint(x: max(geometry.screenBounds.minX + 16, hiddenSpacer.minX - spacerEdgeInset), y: y)

        case .alwaysHidden:
            if let alwaysSpacer = geometry.alwaysHiddenSpacerFrame {
                // Rightmost slot of AlwaysHidden: right of the last AlwaysHidden item's midX, left of alwaysHiddenSpacer.midX.
                return CGPoint(x: max(geometry.screenBounds.minX + 12, alwaysSpacer.minX - spacerEdgeInset), y: y)
            }
            return CGPoint(x: max(geometry.screenBounds.minX + 12, hiddenSpacer.minX - 28), y: y)
        }
    }

    /// Computes a safe drop point to place a movable item at the rightmost movable slot
    /// of its *current* section (used for intra-section moves where `beforeItemKey == nil`).
    /// Returns `nil` if the item is already the rightmost movable item in `section`.
    public static func intraSectionRightmostDropPoint(
        for section: MenuBarSection,
        movingWindowID: CGWindowID,
        liveItems: [MenuBarItemSnapshot],
        geometry: SpacerGeometry
    ) -> CGPoint? {
        let movableInSection = liveItems.filter {
            $0.currentSection == section && !$0.isSystemImmovable && !$0.isOffscreen
        }
        guard let rightmost = movableInSection.max(by: { $0.frame.maxX < $1.frame.maxX }) else {
            return dropPoint(for: section, geometry: geometry)
        }
        if rightmost.windowID == movingWindowID {
            return nil
        }

        let y = rightmost.frame.midY
        switch section {
        case .shown:
            let desiredX = rightmost.frame.maxX + 4.0
            let leftmostImmovable = liveItems
                .filter { $0.currentSection == .shown && $0.isSystemImmovable && !$0.isOffscreen }
                .min(by: { $0.frame.minX < $1.frame.minX })
            if let immovable = leftmostImmovable {
                let cappedX = min(desiredX, immovable.frame.minX - 2.0)
                return CGPoint(x: max(rightmost.frame.midX + 2.0, cappedX), y: y)
            }
            return CGPoint(x: min(geometry.screenBounds.maxX - 12.0, desiredX), y: y)

        case .hidden:
            if let hiddenSpacer = geometry.hiddenSpacerFrame {
                let cappedX = min(rightmost.frame.maxX + 4.0, hiddenSpacer.minX - 2.0)
                return CGPoint(x: max(rightmost.frame.midX + 2.0, cappedX), y: y)
            }
            return CGPoint(x: rightmost.frame.maxX + 4.0, y: y)

        case .alwaysHidden:
            if let alwaysSpacer = geometry.alwaysHiddenSpacerFrame {
                let cappedX = min(rightmost.frame.maxX + 4.0, alwaysSpacer.minX - 2.0)
                return CGPoint(x: max(rightmost.frame.midX + 2.0, cappedX), y: y)
            }
            return CGPoint(x: rightmost.frame.maxX + 4.0, y: y)
        }
    }
}
