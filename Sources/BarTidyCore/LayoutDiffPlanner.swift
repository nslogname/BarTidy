import Foundation

/// Minimal-diff planner for applying a user's draft menu bar order to the real macOS menu bar
/// with the smallest possible number of simulated Cmd+Drag operations.
public struct LayoutMoveStep: Equatable, Sendable {
    public let itemKey: String
    public let destinationSection: MenuBarSection
    /// If non-nil, drop immediately to the left of this neighbor item; otherwise drop into section anchor.
    public let beforeItemKey: String?

    public init(itemKey: String, destinationSection: MenuBarSection, beforeItemKey: String?) {
        self.itemKey = itemKey
        self.destinationSection = destinationSection
        self.beforeItemKey = beforeItemKey
    }
}

public enum LayoutDiffPlanner {
    /// Folded replicas may be discovered in arbitrary order during startup.
    /// Preserve live membership and leave unsaved items in their original slots.
    public static func savedOrder<T>(_ live: [T], keys: [String], id: (T) -> String) -> [T] {
        let rank = Dictionary(keys.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        let slots = live.indices.filter { rank[id(live[$0])] != nil }
        var result = live
        let sorted = slots.map { live[$0] }.sorted { rank[id($0)]! < rank[id($1)]! }
        for (index, item) in zip(slots, sorted) { result[index] = item }
        return result
    }

    /// A watch or popup reveal is not a user edit. Reinsert only temporary items,
    /// preserving the order of all other icons, including newly launched apps.
    public static func draftBaseline(live: [MenuBarSection: [String]], temporary: [String: MenuBarSection],
                                     saved: [String: [String]]) -> [MenuBarSection: [String]] {
        let present = Set(live.values.joined())
        var result = live.mapValues { $0.filter { temporary[$0] == nil } }
        for section in MenuBarSection.allCases {
            let order = saved[section.rawValue] ?? []
            let returning = temporary.keys.filter { temporary[$0] == section && present.contains($0) }
            var keys = result[section] ?? []
            for key in returning.sorted() where !order.contains(key) { keys.append(key) }
            for (index, key) in order.enumerated().reversed() where returning.contains(key) && !keys.contains(key) {
                let next = order.dropFirst(index + 1).first(where: keys.contains)
                keys.insert(key, at: next.flatMap { keys.firstIndex(of: $0) } ?? keys.endIndex)
            }
            result[section] = keys
        }
        return result
    }

    /// Computes the Longest Common Subsequence (LCS) of keys shared in the same relative order.
    /// Items inside the LCS do NOT need to be dragged when reordering within a section!
    public static func longestCommonSubsequence(_ a: [String], _ b: [String]) -> Set<String> {
        let m = a.count
        let n = b.count
        guard m > 0, n > 0 else { return [] }

        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in 1...m {
            for j in 1...n {
                if a[i - 1] == b[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1] + 1
                } else {
                    dp[i][j] = max(dp[i - 1][j], dp[i][j - 1])
                }
            }
        }

        var result: Set<String> = []
        var i = m
        var j = n
        while i > 0 && j > 0 {
            if a[i - 1] == b[j - 1] {
                result.insert(a[i - 1])
                i -= 1
                j -= 1
            } else if dp[i - 1][j] >= dp[i][j - 1] {
                i -= 1
            } else {
                j -= 1
            }
        }
        return result
    }

    /// Computes minimal move steps to transform `liveSections` into `draftSections`.
    /// - Parameters:
    ///   - liveSections: Current physical left-to-right keys per section (movable items only).
    ///   - draftSections: Desired left-to-right keys per section (movable items only).
    ///   - immovableKeys: System-pinned keys (Clock, Control Center) that cannot be dragged.
    public static func planMinimalMoves(
        liveSections: [MenuBarSection: [String]],
        draftSections: [MenuBarSection: [String]],
        immovableKeys: Set<String> = []
    ) -> [LayoutMoveStep] {
        var liveSectionOfKey: [String: MenuBarSection] = [:]
        for (sec, keys) in liveSections {
            for k in keys { liveSectionOfKey[k] = sec }
        }

        var steps: [LayoutMoveStep] = []
        var alreadyMoved: Set<String> = []

        // Pass 1: Cross-section moves first (move items whose section changed).
        for section in [MenuBarSection.shown, .hidden, .alwaysHidden] {
            let desired = (draftSections[section] ?? []).filter { !immovableKeys.contains($0) }
            for key in desired {
                if let currentSec = liveSectionOfKey[key], currentSec != section {
                    // Prefer placing relative to a stable right-hand neighbor already in target section if possible.
                    steps.append(LayoutMoveStep(
                        itemKey: key,
                        destinationSection: section,
                        beforeItemKey: nil
                    ))
                    alreadyMoved.insert(key)
                }
            }
        }

        // Pass 2: Intra-section order fixes using LCS so already-ordered icons stay untouched!
        for section in [MenuBarSection.shown, .hidden, .alwaysHidden] {
            let desired = (draftSections[section] ?? []).filter { !immovableKeys.contains($0) }
            guard desired.count >= 2 else { continue }

            let liveInSection = (liveSections[section] ?? []).filter { !immovableKeys.contains($0) && desired.contains($0) }
            let stableAnchorSet = longestCommonSubsequence(liveInSection, desired)

            // Process right-to-left so each moved item can safely anchor directly left of its already-settled right neighbor!
            for idx in stride(from: desired.count - 1, through: 0, by: -1) {
                let key = desired[idx]
                if stableAnchorSet.contains(key) && !alreadyMoved.contains(key) {
                    continue
                }
                let rightNeighbor = (idx + 1 < desired.count) ? desired[idx + 1] : nil
                // Items moved in pass 1 always get a follow-up placement: the Shown anchor is the *left* end of Shown,
                // and for Hidden / AlwaysHidden the executor skips the drag when the item already sits rightmost.
                steps.append(LayoutMoveStep(
                    itemKey: key,
                    destinationSection: section,
                    beforeItemKey: rightNeighbor
                ))
            }
        }

        return steps
    }
}
