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
}
