import Foundation

/// macOS 27+: MenuBarAgent keeps the order of every status item, including the ones folded into the system
/// « overflow, in `TrailingItemPreferredPositions` (distance from the right edge, larger = further left).
/// Writing a position moves the item immediately, so it replaces Cmd+drag for items that may not be visible.
public enum MenuBarAgentLayout {
    /// One item in a desired right-to-left order, for `plannedPositions(for:)`.
    public struct Slot: Equatable, Sendable {
        public let key: String
        /// Current position, nil when MenuBarAgent has none yet.
        public let position: Int?
        /// Fixed slots (clock, Control Center, the BarTidy toggle) keep their position and bound the others.
        public let isFixed: Bool

        public init(key: String, position: Int?, isFixed: Bool) {
            self.key = key
            self.position = position
            self.isFixed = isFixed
        }
    }

    /// Keys of BarTidy's spacers; their positions are the zone boundaries.
    public struct ZoneAnchors: Equatable, Sendable {
        public let hiddenSpacerKey: String
        /// Nil while the Always Hidden zone is disabled, so a stale saved position is ignored.
        public let alwaysHiddenSpacerKey: String?

        public init(hiddenSpacerKey: String, alwaysHiddenSpacerKey: String?) {
            self.hiddenSpacerKey = hiddenSpacerKey
            self.alwaysHiddenSpacerKey = alwaysHiddenSpacerKey
        }
    }

    public static let positionsKey = "TrailingItemPreferredPositions"

    /// Gap between renumbered neighbors, leaving room for later single inserts.
    private static let renumberStep = 16

    private static let statusPrefix = "status:"

    private static let keySeparator = "::"

    /// MenuBarAgent system extras (`AXIdentifier`) and their plist keys.
    private static let moduleKeysByIdentifier: [String: String] = [
        "com.apple.menuextra.clock": "module:Clock",
        "com.apple.menuextra.controlcenter": "module:BentoBox-0",
        "com.apple.menuextra.wifi": "module:WiFi",
        "com.apple.menuextra.focusmode": "module:FocusModes",
        "com.apple.menuextra.battery": "module:Battery"
    ]

    /// Folder of MenuBarAgent's preferences. macOS keeps other apps out until the user picks it in an open panel.
    public static var settingsFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/com.apple.MenuBar/Library/Preferences", isDirectory: true)
    }

    /// The preferences domain, addressed by path because it lives in MenuBarAgent's group container.
    private static var domain: CFString {
        settingsFolder.appendingPathComponent("com.apple.MenuBar").path as CFString
    }

    /// Whether macOS lets BarTidy use the saved positions. Never shows a prompt.
    public static func isAccessible() -> Bool {
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) != nil
    }

    /// Reads every saved position.
    /// - Returns: Positions by plist key, always with the app's bundle ID (see `AgentKeyAliases`); empty when unavailable.
    public static func readPositions() -> [String: Int] {
        AgentKeyAliases.current().reading(savedPositions())
    }

    /// Keeps BarTidy's layout after it was moved to another folder. Call before its items go into the bar.
    /// - Parameter item: Autosave name of an item that is always there.
    public static func adoptOwnPositions(item: String) {
        let saved = savedPositions()
        guard let app = AgentKeyAliases.App.current, let positions = AgentKeyAliases.current().handingOver(app, item: item, in: saved) else {
            return
        }
        save(positions)
    }

    /// 系统保存的原样，键里可能是可执行文件名。只用来判断有没有变化，平时用 `readPositions()`。
    public static func savedPositions() -> [String: Int] {
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let raw = CFPreferencesCopyValue(positionsKey as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let dict = raw as? [String: Any] else {
            return [:]
        }
        return dict.compactMapValues { ($0 as? NSNumber)?.intValue }
    }

    /// Merges `updates` into the saved positions; MenuBarAgent re-lays out the bar right away.
    /// - Parameter updates: New positions by plist key.
    /// - Returns: True when the write went through and reading the domain back shows every update.
    @discardableResult
    public static func writePositions(_ updates: [String: Int]) -> Bool {
        guard !updates.isEmpty else {
            return true
        }
        var merged = readPositions()
        for (key, position) in updates {
            merged[key] = max(0, position)
        }
        // A refused write still reads back as if it had worked.
        guard store(merged) else {
            return false
        }
        let stored = readPositions()
        return updates.allSatisfy { stored[$0.key] == max(0, $0.value) }
    }

    /// Deletes saved positions.
    /// - Parameter keys: Plist keys to delete; unknown ones are ignored.
    public static func removePositions(_ keys: Set<String>) {
        let current = readPositions()
        guard !keys.isDisjoint(with: current.keys) else {
            return
        }
        store(current.filter { !keys.contains($0.key) })
    }

    @discardableResult
    private static func store(_ positions: [String: Int]) -> Bool {
        save(AgentKeyAliases.current().writing(positions))
    }

    @discardableResult
    private static func save(_ positions: [String: Int]) -> Bool {
        CFPreferencesSetValue(positionsKey as CFString, positions as CFDictionary, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    /// Zone of an item from its saved position, valid whether or not the item is currently visible.
    /// - Parameters:
    ///   - position: The item's saved position.
    ///   - positions: Result of `readPositions()`.
    ///   - anchors: BarTidy's spacer keys.
    /// - Returns: The zone, or nil when the Hidden spacer has no saved position yet.
    public static func section(ofPosition position: Int, positions: [String: Int], anchors: ZoneAnchors) -> MenuBarSection? {
        guard let hiddenBoundary = positions[anchors.hiddenSpacerKey] else {
            return nil
        }
        if let key = anchors.alwaysHiddenSpacerKey, let alwaysHiddenBoundary = positions[key], position > alwaysHiddenBoundary {
            return .alwaysHidden
        }
        return position > hiddenBoundary ? .hidden : .shown
    }

    /// Puts each fill spacer directly left of its zone spacer, so no icon can sit between them.
    /// - Parameters:
    ///   - order: Keys, rightmost first.
    ///   - fillKeys: Fill spacer keys by the key of the spacer they follow, whether or not `order` holds them.
    public static func order(_ order: [String], placingFillSpacers fillKeys: [String: String]) -> [String] {
        order.filter { !fillKeys.values.contains($0) }.flatMap { key in [key] + (fillKeys[key].map { [$0] } ?? []) }
    }

    /// Puts one key directly beside another.
    /// - Parameters:
    ///   - order: Keys, rightmost first.
    ///   - key: The key to move.
    ///   - isLeft: Side of `anchor` it goes to.
    /// - Returns: The new order, or nil without `anchor`.
    public static func order(_ order: [String], placing key: String, leftOf isLeft: Bool, _ anchor: String) -> [String]? {
        var result = order.filter { $0 != key }
        guard let index = result.firstIndex(of: anchor) else {
            return nil
        }
        result.insert(key, at: isLeft ? index + 1 : index)
        return result
    }

    /// Plist key of a third-party status item.
    public static func statusKey(bundleID: String, autosaveName: String) -> String {
        statusPrefix + bundleID + keySeparator + autosaveName
    }

    /// Bundle ID inside a third-party status item's key.
    /// - Returns: The bundle ID, or nil for `module:` keys.
    public static func bundleID(ofStatusKey key: String) -> String? {
        guard key.hasPrefix(statusPrefix), let separator = key.range(of: keySeparator) else {
            return nil
        }
        return String(key[key.index(key.startIndex, offsetBy: statusPrefix.count)..<separator.lowerBound])
    }

    /// Plist key of a MenuBarAgent system extra.
    /// - Parameter identifier: The item's `AXIdentifier`.
    /// - Returns: Its `module:` key, or nil when unknown.
    public static func moduleKey(forIdentifier identifier: String) -> String? {
        moduleKeysByIdentifier[identifier]
    }

    /// Keys saved for one app, right to left (ascending position), matching its items' right-to-left order.
    /// - Parameters:
    ///   - bundleID: The app's bundle identifier.
    ///   - positions: Result of `readPositions()`.
    /// - Returns: The app's keys; stale ones of items it no longer shows are included.
    public static func statusKeys(forBundleID bundleID: String, in positions: [String: Int]) -> [String] {
        let prefix = statusPrefix + bundleID + keySeparator
        return positions.keys
            .filter { $0.hasPrefix(prefix) }
            .sorted { (positions[$0] ?? 0, $0) < (positions[$1] ?? 0, $1) }
    }

    /// Current right-to-left order of the given keys by saved position; keys without one are left out.
    public static func currentOrder(of keys: Set<String>, positions: [String: Int]) -> [String] {
        keys.filter { positions[$0] != nil }.sorted { (positions[$0]!, $0) < (positions[$1]!, $1) }
    }

    /// Moves keys to the edge of their destination zone next to the spacer they cross, like a Cmd+drag would:
    /// Shown items become the leftmost Shown item, Hidden / Always Hidden ones the rightmost of their zone. Items moved together keep their order.
    /// - Parameters:
    ///   - moves: Destination zone by key.
    ///   - order: Current right-to-left order, spacers included.
    ///   - anchors: BarTidy's spacer keys.
    /// - Returns: The new right-to-left order, or nil when a needed spacer is missing from `order`.
    public static func order(moving moves: [String: MenuBarSection], in order: [String], anchors: ZoneAnchors) -> [String]? {
        var result = order.filter { moves[$0] == nil }
        // Each item lands right beside the spacer, so insert the farthest first to keep their order.
        let moving = order.filter { moves[$0] != nil } + moves.keys.filter { !order.contains($0) }.sorted()
        for key in moving.filter({ moves[$0] == .shown }) + moving.reversed().filter({ moves[$0] != .shown }) {
            guard let destination = moves[key] else { continue }
            let anchor = destination == .alwaysHidden ? (anchors.alwaysHiddenSpacerKey ?? anchors.hiddenSpacerKey) : anchors.hiddenSpacerKey
            guard let index = result.firstIndex(of: anchor) else {
                return nil
            }
            result.insert(key, at: destination == .shown ? index : index + 1)
        }
        return result
    }

    /// Right-to-left order for a Layout Manager draft. The toggle keeps the number of Shown items on its right,
    /// not counting icons that join or leave the zone. Apps that are not running stay in their zone, beside the same icon.
    /// - Parameters:
    ///   - draft: Persistence keys per zone, left to right.
    ///   - agentKeys: MenuBarAgent key by persistence key; items without one are skipped.
    ///   - anchors: BarTidy's spacer keys.
    ///   - toggleKey: The ••• toggle's key.
    ///   - positions: Result of `readPositions()`.
    /// - Returns: The desired right-to-left order of MenuBarAgent keys, without duplicates.
    public static func order(
        draft: [MenuBarSection: [String]],
        agentKeys: [String: String],
        anchors: ZoneAnchors,
        toggleKey: String?,
        positions: [String: Int]
    ) -> [String] {
        func rightToLeft(_ section: MenuBarSection) -> [String] {
            (draft[section] ?? []).reversed().compactMap { agentKeys[$0] }
        }
        var shown = rightToLeft(.shown)
        if let toggleKey, let togglePosition = positions[toggleKey] {
            let zoneEnd = positions[anchors.hiddenSpacerKey] ?? Int.max
            let staying = shown.filter { (positions[$0] ?? Int.max) < zoneEnd }
            let onItsRight = staying.filter { positions[$0]! < togglePosition }.count
            let rightNeighbor = staying.prefix(onItsRight).last.flatMap(shown.firstIndex(of:))
            shown.insert(toggleKey, at: rightNeighbor.map { $0 + 1 } ?? 0)
        }
        var zones: [MenuBarSection: [String]] = [.shown: shown, .hidden: rightToLeft(.hidden), .alwaysHidden: rightToLeft(.alwaysHidden)]
        let listed = Set(zones.values.joined()).union([anchors.hiddenSpacerKey, anchors.alwaysHiddenSpacerKey].compactMap { $0 })
        insertAbsent(into: &zones, listed: listed, anchors: anchors, positions: positions)
        let order = (zones[.shown] ?? []) + [anchors.hiddenSpacerKey] + (zones[.hidden] ?? [])
            + [anchors.alwaysHiddenSpacerKey].compactMap { $0 } + (zones[.alwaysHidden] ?? [])
        var seen: Set<String> = []
        return order.filter { seen.insert($0).inserted }
    }

    /// 没在场的键（应用没在运行）留在原分区，跟在原来右边最近的、仍在该分区的图标后面。
    /// - Parameters:
    ///   - zones: 各分区在场的键，从右到左。
    ///   - listed: 在场的键和间隔器。
    private static func insertAbsent(
        into zones: inout [MenuBarSection: [String]], listed: Set<String>, anchors: ZoneAnchors, positions: [String: Int]
    ) {
        var passed: [MenuBarSection: [String]] = [:]
        for key in currentOrder(of: Set(positions.keys), positions: positions) {
            guard let position = positions[key], let section = section(ofPosition: position, positions: positions, anchors: anchors) else { continue }
            if !listed.contains(key) {
                let zone = zones[section] ?? []
                let neighbor = passed[section]?.last(where: zone.contains).flatMap(zone.firstIndex(of:))
                zones[section, default: []].insert(key, at: neighbor.map { $0 + 1 } ?? 0)
            }
            passed[section, default: []].append(key)
        }
    }

    /// Puts the keys an icon may be using instead right next to its assumed key, so the icon moves whichever it uses.
    /// - Parameters:
    ///   - order: Desired right-to-left order.
    ///   - alternates: `AgentKeyMatcher.Match.alternates` by assumed key.
    ///   - positions: Result of `readPositions()`, whose order the keys of one icon keep.
    public static func order(_ order: [String], keepingTogether alternates: [String: [String]], positions: [String: Int]) -> [String] {
        let grouped = Set(order.flatMap { alternates[$0] ?? [] })
        return order.filter { !grouped.contains($0) }.flatMap { key in
            alternates[key].map { currentOrder(of: Set($0 + [key]), positions: positions) } ?? [key]
        }
    }

    /// Computes the fewest position changes that produce a desired right-to-left order. Fixed slots keep their
    /// position and split the order into segments; inside a segment the longest already-ordered run keeps its
    /// positions (ties included, as MenuBarAgent already shows them that way) and the rest are placed strictly
    /// between their neighbors, renumbering the segment only when out of room.
    /// - Parameter order: Desired order, rightmost first, without duplicate keys.
    /// - Returns: New positions for the keys that must change.
    public static func plannedPositions(for order: [Slot]) -> [String: Int] {
        var updates: [String: Int] = [:]
        var lower: Int?
        var segment: [Slot] = []
        for slot in order {
            if slot.isFixed, let position = slot.position {
                updates.merge(plan(segment: segment, lower: lower, upper: position)) { _, new in new }
                segment.removeAll()
                lower = max(lower ?? position, position)
            } else {
                segment.append(slot)
            }
        }
        updates.merge(plan(segment: segment, lower: lower, upper: nil)) { _, new in new }
        return updates
    }

    /// Places one segment strictly between `lower` and `upper`.
    private static func plan(segment: [Slot], lower: Int?, upper: Int?) -> [String: Int] {
        guard !segment.isEmpty else {
            return [:]
        }
        let floor = lower ?? -1
        let kept = longestIncreasingRun(segment, above: floor, below: upper)
        var targets: [Int?] = segment.indices.map { kept.contains($0) ? segment[$0].position : nil }
        if !fillGaps(&targets, floor: floor, ceiling: upper) {
            targets = Array(repeating: nil, count: segment.count)
            if !fillGaps(&targets, floor: floor, ceiling: upper) {
                // No room below the next fixed slot: keep the order and let it cross that slot.
                targets = segment.indices.map { floor + renumberStep * ($0 + 1) }
            }
        }
        var updates: [String: Int] = [:]
        for (index, slot) in segment.enumerated() {
            if let target = targets[index], target != slot.position {
                updates[slot.key] = target
            }
        }
        return updates
    }

    /// Indices of the longest non-decreasing run of known positions within the bounds.
    private static func longestIncreasingRun(_ segment: [Slot], above floor: Int, below ceiling: Int?) -> Set<Int> {
        let candidates = segment.indices.filter { index in
            guard let position = segment[index].position else {
                return false
            }
            return position >= floor && (ceiling.map { position <= $0 } ?? true)
        }
        var lengths: [Int: Int] = [:]
        var previous: [Int: Int] = [:]
        var best: Int?
        for (offset, index) in candidates.enumerated() {
            lengths[index] = 1
            for earlier in candidates[..<offset] where segment[earlier].position! <= segment[index].position!
                && lengths[earlier]! + 1 > lengths[index]! {
                lengths[index] = lengths[earlier]! + 1
                previous[index] = earlier
            }
            if best == nil || lengths[index]! > lengths[best!]! {
                best = index
            }
        }
        var run: Set<Int> = []
        var cursor = best
        while let index = cursor {
            run.insert(index)
            cursor = previous[index]
        }
        return run
    }

    /// Fills nil targets between their known neighbors; returns false when some gap has no integer room.
    private static func fillGaps(_ targets: inout [Int?], floor: Int, ceiling: Int?) -> Bool {
        var start = 0
        while start < targets.count {
            guard targets[start] == nil else {
                start += 1
                continue
            }
            var end = start
            while end < targets.count, targets[end] == nil {
                end += 1
            }
            let low = start == 0 ? floor : targets[start - 1]!
            let high = end < targets.count ? targets[end] : ceiling
            let count = end - start
            if let high {
                guard high - low > count else {
                    return false
                }
                for offset in 0..<count {
                    targets[start + offset] = low + (high - low) * (offset + 1) / (count + 1)
                }
            } else {
                for offset in 0..<count {
                    targets[start + offset] = low + renumberStep * (offset + 1)
                }
            }
            start = end
        }
        return true
    }
}
