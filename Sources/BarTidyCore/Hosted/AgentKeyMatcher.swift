import Foundation

/// macOS 27+: finds which of an app's saved MenuBarAgent keys its icons use. macOS never deletes a key, so an app that
/// renamed its icon leaves a stale one behind, and Accessibility does not tell which key an icon has.
public struct AgentKeyMatcher {
    /// One visible icon.
    public struct Icon: Equatable, Sendable {
        /// Nil for system extras.
        public let bundleID: String?
        /// Key of a system extra, whose identifier names it.
        public let moduleKey: String?

        public init(bundleID: String?, moduleKey: String? = nil) {
            self.bundleID = bundleID
            self.moduleKey = moduleKey
        }
    }

    public struct Match: Equatable, Sendable {
        public let key: String?
        /// Other keys the icon may be using instead. They have to be moved along with `key`.
        public let alternates: [String]

        public init(key: String?, alternates: [String] = []) {
            self.key = key
            self.alternates = alternates
        }
    }

    private struct Proof {
        let savedKeys: Set<String>
        let keys: [String]
    }

    /// Keys proven earlier, for scans where the neighbors are folded away. Void once the app saves another key.
    private var proofs: [String: Proof] = [:]

    public init() {}

    /// - Parameters:
    ///   - icons: Visible icons, right to left.
    ///   - positions: Result of `MenuBarAgentLayout.readPositions()`.
    ///   - isOrderReliable: False when the icons' order on screen is in doubt. It then neither proves nor refutes a key.
    /// - Returns: One match per icon.
    public mutating func match(_ icons: [Icon], positions: [String: Int], isOrderReliable: Bool = true) -> [Match] {
        let indices = Dictionary(grouping: icons.indices.filter { icons[$0].bundleID != nil }) { icons[$0].bundleID! }
        var matches = icons.map { Match(key: $0.moduleKey) }
        var ambiguous: [(bundleID: String, keys: [String])] = []
        for (bundleID, members) in indices {
            // An app's icons and keys are both ordered right to left, because « folds an app's leftmost icons first.
            let keys = MenuBarAgentLayout.statusKeys(forBundleID: bundleID, in: positions)
            guard !keys.isEmpty else { continue }
            for (ordinal, index) in members.enumerated() {
                // Instances of the same app share their autosave names, hence their keys.
                matches[index] = Match(key: keys[min(ordinal, keys.count - 1)])
            }
            if keys.count > members.count {
                ambiguous.append((bundleID, keys))
            } else if keys.count == members.count {
                proofs[bundleID] = Proof(savedKeys: Set(keys), keys: keys)
            }
        }

        let uncertain = Set(ambiguous.flatMap { indices[$0.bundleID] ?? [] })
        var known = icons.indices.map { index in
            uncertain.contains(index) ? nil : matches[index].key.flatMap { positions[$0] }
        }
        // An app whose keys turn out to be certain helps to tell the next one's apart.
        var hasNewNeighbor = true
        while hasNewNeighbor {
            hasNewNeighbor = false
            for (bundleID, keys) in ambiguous {
                let members = indices[bundleID] ?? []
                let resolved = resolve(members, bundleID: bundleID, keys: keys, known: known, positions: positions, isOrderReliable: isOrderReliable)
                for (index, match) in zip(members, resolved) {
                    matches[index] = match
                    if known[index] == nil, resolved.allSatisfy(\.alternates.isEmpty) {
                        known[index] = match.key.flatMap { positions[$0] }
                        hasNewNeighbor = true
                    }
                }
            }
        }
        return matches
    }

    /// Picks the keys whose positions lie between those of the icons on either side.
    private mutating func resolve(
        _ members: [Int], bundleID: String, keys: [String], known: [Int?], positions: [String: Int], isOrderReliable: Bool
    ) -> [Match] {
        let fitting = members.map { index -> [String] in
            guard isOrderReliable else { return [] }
            let lower = known[..<index].last { $0 != nil } ?? nil
            let upper = known[(index + 1)...].first { $0 != nil } ?? nil
            return keys.filter { key in
                let position = positions[key] ?? 0
                return position >= (lower ?? Int.min) && position <= (upper ?? Int.max)
            }
        }
        // Nothing fits when the saved order and the bar disagree, e.g. before a rewritten layout took effect.
        // Such a bar proves nothing, so it does not refute an earlier proof either.
        if let proof = proofs[bundleID], proof.savedKeys == Set(keys), proof.keys.count >= members.count,
           fitting.contains(where: \.isEmpty) || zip(fitting, proof.keys).allSatisfy({ $0.contains($1) }) {
            return proof.keys.prefix(members.count).map { Match(key: $0) }
        }

        let leads = Self.increasingPicks(from: fitting, order: keys) ?? Array(keys.prefix(members.count))
        let pool = fitting.contains(where: \.isEmpty) ? Set(keys) : Set(fitting.joined())
        let alternates = keys.filter { pool.contains($0) && !leads.contains($0) }
        if alternates.isEmpty {
            proofs[bundleID] = Proof(savedKeys: Set(keys), keys: leads)
        }
        let rank = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, $0) })
        return leads.enumerated().map { ordinal, lead in
            Match(key: lead, alternates: alternates.filter { alternate in
                let owner = leads.lastIndex { rank[$0]! < rank[alternate]! } ?? 0
                return owner == ordinal
            })
        }
    }

    /// One key per icon in saved order, or nil when the icons cannot all get one.
    private static func increasingPicks(from fitting: [[String]], order: [String]) -> [String]? {
        var picks: [String] = []
        var next = 0
        for candidates in fitting {
            guard let rank = order.indices.first(where: { $0 >= next && candidates.contains(order[$0]) }) else { return nil }
            picks.append(order[rank])
            next = rank + 1
        }
        return picks
    }
}
