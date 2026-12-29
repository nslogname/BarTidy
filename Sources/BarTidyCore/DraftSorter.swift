import Foundation

/// Sorts one Layout Manager strip by name.
public enum DraftSorter {
    /// - Parameters:
    ///   - keys: The strip's keys, left to right.
    ///   - names: Display name by key. Keys without one (fixed icons, the new-apps marker) keep their slot.
    ///   - ascending: True for A to Z from left to right.
    /// - Returns: The sorted keys; icons with equal names keep their order.
    public static func sorted(_ keys: [String], names: [String: String], ascending: Bool) -> [String] {
        let wanted: ComparisonResult = ascending ? .orderedAscending : .orderedDescending
        let named = keys.enumerated().compactMap { offset, key in names[key].map { (offset: offset, key: key, name: $0) } }
        var sorted = named.sorted { lhs, rhs in
            let result = lhs.name.localizedStandardCompare(rhs.name)
            return result == .orderedSame ? lhs.offset < rhs.offset : result == wanted
        }.map(\.key).makeIterator()
        return keys.map { names[$0] == nil ? $0 : sorted.next() ?? $0 }
    }
}
