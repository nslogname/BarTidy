import Foundation
import CoreGraphics

/// Pure geometric classifier for determining which section a status item currently inhabits
/// and calculating safe Cmd+Drag drop coordinates for moving items across sentinel spacers.
public enum SectionClassifier {
    /// Width threshold above which a sentinel spacer is considered actively blocking/pushing items offscreen.
    public static let collapsedSpacerWidthThreshold: CGFloat = 400.0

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

        switch destination {
        case .shown:
            // Drop cleanly to the right of hiddenSpacer (leftmost edge of Shown zone).
            return CGPoint(x: hiddenSpacer.maxX + 18, y: y)

        case .hidden:
            if let alwaysSpacer = geometry.alwaysHiddenSpacerFrame,
               alwaysSpacer.minX < hiddenSpacer.minX {
                let gap = hiddenSpacer.minX - alwaysSpacer.maxX
                if gap >= 26 {
                    // Plenty of room between spacers: land 20pt inside hidden zone so macOS decisively crosses hiddenSpacer.
                    return CGPoint(x: hiddenSpacer.minX - 20, y: y)
                }
                if gap >= 8 {
                    return CGPoint(x: alwaysSpacer.maxX + gap / 2.0, y: y)
                }
                // Spacers are touching: never jump past alwaysSpacer.midX.
                let safeMin = alwaysSpacer.midX + 4.0
                let safeMax = hiddenSpacer.minX - 1.0
                let x = safeMax >= safeMin ? (safeMin + safeMax) / 2.0 : alwaysSpacer.maxX
                return CGPoint(x: x, y: y)
            }
            return CGPoint(x: max(geometry.screenBounds.minX + 16, hiddenSpacer.minX - 20), y: y)

        case .alwaysHidden:
            if let alwaysSpacer = geometry.alwaysHiddenSpacerFrame {
                return CGPoint(x: max(geometry.screenBounds.minX + 12, alwaysSpacer.minX - 22), y: y)
            }
            return CGPoint(x: max(geometry.screenBounds.minX + 12, hiddenSpacer.minX - 28), y: y)
        }
    }
}
