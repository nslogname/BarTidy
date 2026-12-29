import Foundation

/// Finds icons the user ⌘-dragged into another zone in the menu bar itself, so that zone can be saved as their rule.
/// Without it the next alignment would move them back.
public enum ManualMoves {
    /// - Parameters:
    ///   - items: A scan taken after the drop, with the zones expanded.
    ///   - previous: Each icon's zone before the drag, by persistence key.
    ///   - preferences: Saved rules. An icon not scanned before the drag gets a rule only when it has none, since
    ///     one with a rule may just be waiting to be moved back.
    /// - Returns: The rules to save, by persistence key.
    public static func rules(
        items: [MenuBarItemSnapshot],
        previous: [String: MenuBarSection],
        preferences: BarTidyPreferences
    ) -> [String: MenuBarSection] {
        let moved = items.filter { item in
            guard !item.isSystemImmovable else { return false }
            return previous[item.id].map { $0 != item.currentSection } ?? (preferences.explicitRule(for: item.identity) == nil)
        }
        return Dictionary(moved.map { ($0.id, $0.currentSection) }, uniquingKeysWith: { first, _ in first })
    }

    /// macOS 27+: a drop makes MenuBarAgent renumber the icons in the bar but not those of apps that are not running,
    /// so these can end up on the other side of a spacer and would be in the wrong zone at the next launch.
    /// - Parameters:
    ///   - previous: Saved positions before the drag.
    ///   - current: Saved positions after it.
    ///   - present: Keys of the icons in the bar, whose new zones are what the user wants.
    ///   - anchors: BarTidy's spacer keys.
    /// - Returns: The zone to move each such icon back to, by MenuBarAgent key.
    public static func drifted(
        previous: [String: Int],
        current: [String: Int],
        present: Set<String>,
        anchors: MenuBarAgentLayout.ZoneAnchors
    ) -> [String: MenuBarSection] {
        let spacers = [anchors.hiddenSpacerKey, anchors.alwaysHiddenSpacerKey]
        var moves: [String: MenuBarSection] = [:]
        for (key, position) in previous where !present.contains(key) && !spacers.contains(key) {
            guard let now = current[key],
                  let before = MenuBarAgentLayout.section(ofPosition: position, positions: previous, anchors: anchors),
                  before != MenuBarAgentLayout.section(ofPosition: now, positions: current, anchors: anchors) else {
                continue
            }
            moves[key] = before
        }
        return moves
    }
}
