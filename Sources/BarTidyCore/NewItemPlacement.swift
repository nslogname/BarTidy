import Foundation
import CoreGraphics

/// macOS 27+: puts icons of apps BarTidy has never seen at the "new apps" marker of the Layout Manager.
/// Each icon is placed once; afterwards it stays wherever the user moves it.
public enum NewItemPlacement {
    /// The marker's entry in a section's saved order. Item keys always contain "#", so it cannot clash with one.
    public static let markerKey = "bartidy.new-items"

    /// More new apps than this at once means the saved positions were reset or renamed, not that apps were installed.
    public static let maxNewAppsPerPass = 5

    /// AppKit's autosave name for an app's first status item.
    private static let defaultAutosaveName = "Item-0"

    /// Adds the marker to a section's live order, next to the neighbors it was saved with.
    /// - Parameters:
    ///   - live: Current persistence keys, left to right.
    ///   - saved: The section's order when the layout was last applied, left to right.
    ///   - section: Section holding the marker; decides the edge used when no saved neighbor is left.
    /// - Returns: `live` with the marker inserted.
    public static func insertingMarker(into live: [String], saved: [String], section: MenuBarSection) -> [String] {
        var result = live
        if let marker = saved.firstIndex(of: markerKey) {
            if let index = saved[(marker + 1)...].lazy.compactMap({ live.firstIndex(of: $0) }).first {
                result.insert(markerKey, at: index)
                return result
            }
            if let index = saved[..<marker].reversed().lazy.compactMap({ live.firstIndex(of: $0) }).first {
                result.insert(markerKey, at: index + 1)
                return result
            }
        }
        result.insert(markerKey, at: section == .shown ? 0 : live.count)
        return result
    }

    /// Saved keys that belong to a running app and were never seen before.
    /// - Parameters:
    ///   - positions: Result of `MenuBarAgentLayout.readPositions()`.
    ///   - known: Keys seen so far.
    ///   - runningBundleIDs: Bundle IDs of running apps, BarTidy excluded.
    /// - Returns: New keys, right to left.
    public static func newKeys(positions: [String: Int], known: Set<String>, runningBundleIDs: Set<String>) -> [String] {
        let fresh = positions.keys.filter { key in
            !known.contains(key) && MenuBarAgentLayout.bundleID(ofStatusKey: key).map(runningBundleIDs.contains) == true
        }
        return MenuBarAgentLayout.currentOrder(of: Set(fresh), positions: positions)
    }

    /// Undoes the side effect of registering a new icon: MenuBarAgent makes room by raising its neighbors'
    /// positions, which can push Shown items past the Hidden spacer.
    /// - Parameters:
    ///   - current: Saved positions after the registration.
    ///   - previous: Saved positions before it.
    /// - Returns: `current` with every icon that existed before back at its previous position.
    public static func undoingDrift(in current: [String: Int], previous: [String: Int]) -> [String: Int] {
        current.merging(previous.filter { current[$0.key] != nil }) { _, before in before }
    }

    /// Finds icons that ended up on the other side of the Hidden spacer although nobody moved them. The spacer is out
    /// of the bar while the Hidden zone is open, so when any new icon, a system one included, makes MenuBarAgent
    /// renumber the bar meanwhile, the spacer keeps its old position and Hidden icons get lower ones.
    /// - Parameters:
    ///   - current: Saved positions now.
    ///   - previous: The last saved positions known to be right.
    ///   - anchors: BarTidy's spacer keys.
    /// - Returns: The right-to-left order to write and the positions to plan it from, or nil when every icon is still
    ///   on its side. New icons stay next to the icon on their right and have no position yet.
    public static func undoingSpacerDrift(
        in current: [String: Int], previous: [String: Int], anchors: MenuBarAgentLayout.ZoneAnchors
    ) -> (order: [String], positions: [String: Int])? {
        let spacers = [anchors.hiddenSpacerKey, anchors.alwaysHiddenSpacerKey]
        guard let before = previous[anchors.hiddenSpacerKey], let now = current[anchors.hiddenSpacerKey],
              previous.contains(where: { key, position in
                  !spacers.contains(key) && current[key].map { ($0 > now) != (position > before) } == true
              }) else {
            return nil
        }
        let positions = undoingDrift(in: current, previous: previous).filter { previous[$0.key] != nil }
        var order = MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions)
        var neighbor: String?
        for key in MenuBarAgentLayout.currentOrder(of: Set(current.keys), positions: current) where !spacers.contains(key) {
            if positions[key] == nil {
                order.insert(key, at: neighbor.flatMap(order.firstIndex(of:)).map { $0 + 1 } ?? 0)
            }
            neighbor = key
        }
        return (order, positions)
    }

    /// Right-to-left order with new icons in place. An icon of an app whose other icons all share a section joins
    /// them there; every other one goes to the marker.
    /// - Parameters:
    ///   - newKeys: Result of `newKeys(positions:known:runningBundleIDs:)`.
    ///   - layout: Persistence keys of the marker's section including the marker, left to right.
    ///   - section: Section holding the marker.
    ///   - agentKeys: MenuBarAgent key by persistence key.
    ///   - positions: Result of `MenuBarAgentLayout.readPositions()`.
    ///   - anchors: BarTidy's spacer keys.
    /// - Returns: The new order, or nil when a needed spacer has no saved position.
    public static func order(
        placing newKeys: [String],
        layout: [String],
        section: MenuBarSection,
        agentKeys: [String: String],
        positions: [String: Int],
        anchors: MenuBarAgentLayout.ZoneAnchors
    ) -> [String]? {
        let fresh = Set(newKeys)
        let current = MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions)
        func liveSection(_ key: String) -> MenuBarSection? {
            positions[key].flatMap { MenuBarAgentLayout.section(ofPosition: $0, positions: positions, anchors: anchors) }
        }

        var order = current.filter { !fresh.contains($0) }
        var atMarker: [String] = []
        for key in newKeys {
            let bundleID = MenuBarAgentLayout.bundleID(ofStatusKey: key)
            let siblings = current.filter { !fresh.contains($0) && MenuBarAgentLayout.bundleID(ofStatusKey: $0) == bundleID }
            if let last = siblings.last, Set(siblings.map(liveSection)).count == 1, let index = order.firstIndex(of: last) {
                order.insert(key, at: index + 1)
            } else {
                atMarker.append(key)
            }
        }
        guard !atMarker.isEmpty else {
            return order
        }

        let neighbors = layout.map { key in
            key == markerKey ? key : agentKeys[key].flatMap { fresh.contains($0) ? nil : $0 }
        }
        if let marker = neighbors.firstIndex(of: markerKey) {
            if let right = neighbors[(marker + 1)...].lazy.compactMap({ $0 }).compactMap({ order.firstIndex(of: $0) }).first {
                order.insert(contentsOf: atMarker, at: right + 1)
                return order
            }
            if let left = neighbors[..<marker].reversed().lazy.compactMap({ $0 }).compactMap({ order.firstIndex(of: $0) }).first {
                order.insert(contentsOf: atMarker, at: left)
                return order
            }
        }
        let moves = Dictionary(atMarker.map { ($0, section) }, uniquingKeysWith: { first, _ in first })
        return MenuBarAgentLayout.order(moving: moves, in: order, anchors: anchors)
    }

    /// Key to save a position under before a just launched app creates its icon, so the icon appears at the marker
    /// right away. MenuBarAgent itself saves a new icon's position only about 10s after it appeared.
    /// - Parameters:
    ///   - bundleID: The launched app.
    ///   - positions: Saved positions.
    ///   - known: Keys seen before.
    /// - Returns: The key AppKit gives an app's first icon unless the app names it, or nil when the app already had one.
    public static func keyToReserve(bundleID: String, positions: [String: Int], known: Set<String>) -> String? {
        let hadIcon = known.union(positions.keys).contains { MenuBarAgentLayout.bundleID(ofStatusKey: $0) == bundleID }
        return hadIcon ? nil : MenuBarAgentLayout.statusKey(bundleID: bundleID, autosaveName: defaultAutosaveName)
    }

    /// Whether the icons on screen follow their saved positions. MenuBarAgent usually applies a rewrite at once,
    /// but sometimes only after it restarts.
    /// - Parameters:
    ///   - items: A scan taken after the rewrite.
    ///   - positions: Saved positions at that time.
    ///   - isCollapsed: True while the Hidden zone is collapsed, when only Shown items may be visible.
    public static func isApplied(items: [MenuBarItemSnapshot], positions: [String: Int], isCollapsed: Bool) -> Bool {
        let visible = items.filter { !$0.isOffscreen && $0.menuBarAgentKey != nil }
        if isCollapsed, visible.contains(where: { $0.currentSection != .shown }) {
            return false
        }
        let saved = visible.sorted { $0.frame.maxX > $1.frame.maxX }.compactMap { $0.menuBarAgentKey.flatMap { positions[$0] } }
        return zip(saved, saved.dropFirst()).allSatisfy { $0 <= $1 }
    }
}
