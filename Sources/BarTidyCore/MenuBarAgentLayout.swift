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

    /// The preferences domain, addressed by path because it lives in MenuBarAgent's group container.
    private static var domain: CFString {
        (NSHomeDirectory() + "/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar") as CFString
    }

    /// Reads every saved position.
    /// - Returns: Positions by plist key; empty when unavailable.
    public static func readPositions() -> [String: Int] {
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let raw = CFPreferencesCopyValue(positionsKey as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let dict = raw as? [String: Any] else {
            return [:]
        }
        return dict.compactMapValues { ($0 as? NSNumber)?.intValue }
    }

    /// Merges `updates` into the saved positions; MenuBarAgent re-lays out the bar right away.
    /// - Parameter updates: New positions by plist key.
    /// - Returns: True when reading the domain back shows every update.
    @discardableResult
    public static func writePositions(_ updates: [String: Int]) -> Bool {
        guard !updates.isEmpty else {
            return true
        }
        var merged = readPositions()
        for (key, position) in updates {
            merged[key] = max(0, position)
        }
        CFPreferencesSetValue(positionsKey as CFString, merged as CFDictionary, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let stored = readPositions()
        return updates.allSatisfy { stored[$0.key] == max(0, $0.value) }
    }

    /// Positions to write when a spacer was removed and MenuBarAgent dropped its saved slot.
    /// The Hidden spacer sits just left of the toggle, or just right of the Always Hidden spacer when that one is already saved.
    /// - Parameters:
    ///   - anchors: BarTidy's spacer keys.
    ///   - toggleKey: The ••• toggle's key, used when the Hidden spacer has to be placed from scratch.
    ///   - positions: Result of `readPositions()`.
    /// - Returns: Only the missing spacer keys and the positions they should take.
    public static func missingAnchorPositions(
        anchors: ZoneAnchors,
        toggleKey: String?,
        positions: [String: Int]
    ) -> [String: Int] {
        var updates: [String: Int] = [:]
        var working = positions
        if working[anchors.hiddenSpacerKey] == nil {
            let hidden: Int
            if let alwaysKey = anchors.alwaysHiddenSpacerKey, let always = working[alwaysKey] {
                let candidate = max(0, always - renumberStep)
                if let toggleKey, let toggle = working[toggleKey], candidate <= toggle {
                    hidden = toggle + max(1, (always - toggle) / 2)
                } else {
                    hidden = candidate
                }
            } else if let toggleKey, let toggle = working[toggleKey] {
                hidden = toggle + renumberStep
            } else {
                hidden = (working.values.max() ?? 0) + renumberStep
            }
            updates[anchors.hiddenSpacerKey] = hidden
            working[anchors.hiddenSpacerKey] = hidden
        }
        if let alwaysKey = anchors.alwaysHiddenSpacerKey, working[alwaysKey] == nil {
            let hidden = working[anchors.hiddenSpacerKey] ?? 0
            updates[alwaysKey] = hidden + renumberStep
        }
        return updates
    }

    /// Overflow fillers belong immediately left of the Hidden spacer. A filler sitting on the Shown
    /// side leaks Hidden items and can paint a wide empty gap on a secondary display.
    public static func overflowFillAnchorPositions(
        fillKeys: [String],
        hiddenSpacerPosition: Int,
        alwaysHiddenSpacerPosition: Int?,
        existing: [String: Int]
    ) -> [String: Int] {
        var updates: [String: Int] = [:]
        let ceiling = alwaysHiddenSpacerPosition ?? (hiddenSpacerPosition + max(renumberStep, fillKeys.count + 2))
        for (index, key) in fillKeys.enumerated() {
            let desired = min(ceiling - 1, hiddenSpacerPosition + index + 1)
            let current = existing[key]
            let pinned = current == desired
            if !pinned {
                updates[key] = max(hiddenSpacerPosition + 1, desired)
            }
        }
        return updates
    }

    /// True for BarTidy overflow fillers that must stay immediately left of the Hidden spacer.
    public static func isHiddenFillKey(_ key: String) -> Bool {
        key.contains("::BarTidy.HiddenFill")
    }

    /// Inactive applications can exhaust the small gap between fixed spacers.
    /// Leave their historical positions untouched when repairing the live layout.
    public static func repairKeys(active: Set<String>, anchors: ZoneAnchors, toggle: String?,
                                  positions: [String: Int]) -> Set<String> {
        var keys = active
        keys.insert(anchors.hiddenSpacerKey)
        if let always = anchors.alwaysHiddenSpacerKey { keys.insert(always) }
        if let toggle { keys.insert(toggle) }
        keys.formUnion(positions.keys.filter(isHiddenFillKey))
        return keys
    }

    /// Pins overflow fillers to the Hidden side of HiddenSpacer and pushes any item that landed
    /// between the spacer and those fillers further left, so a Hidden item is not painted in the gap.
    public static func positionsPinningHiddenFillers(
        fillKeys: [String],
        anchors: ZoneAnchors,
        positions: [String: Int]
    ) -> [String: Int] {
        guard let hidden = positions[anchors.hiddenSpacerKey] else { return [:] }
        var updates = overflowFillAnchorPositions(
            fillKeys: fillKeys,
            hiddenSpacerPosition: hidden,
            alwaysHiddenSpacerPosition: anchors.alwaysHiddenSpacerKey.flatMap { positions[$0] },
            existing: positions
        )
        let merged = positions.merging(updates) { _, new in new }
        let fillPositions = fillKeys.compactMap { merged[$0] }
        guard let lastFill = fillPositions.max() else { return updates }
        var next = lastFill + 1
        let ceiling = anchors.alwaysHiddenSpacerKey.flatMap { merged[$0] } ?? Int.max
        let between = merged.filter { key, position in
            !fillKeys.contains(key)
                && key != anchors.hiddenSpacerKey
                && key != anchors.alwaysHiddenSpacerKey
                && !isHiddenFillKey(key)
                && position > hidden
                && position <= lastFill
        }.sorted { $0.value < $1.value }
        for (key, _) in between where next < ceiling {
            updates[key] = next
            next += 1
        }
        return updates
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

    /// Plist key of a third-party status item.
    public static func statusKey(bundleID: String, autosaveName: String) -> String {
        statusPrefix + bundleID + keySeparator + autosaveName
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

    /// MenuBarAgent sometimes stores a third-party item under the app name or a slug instead of the bundle ID.
    /// - Parameters:
    ///   - bundleID: The owning app's bundle identifier, tried first.
    ///   - ownerName: Localized or process name shown for the item.
    /// - Returns: Candidate `status:` prefixes, bundle ID first, without duplicates.
    public static func identityAliases(bundleID: String?, ownerName: String) -> [String] {
        var aliases: [String] = []
        func append(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !aliases.contains(trimmed) else { return }
            aliases.append(trimmed)
        }
        if let bundleID { append(bundleID) }
        append(ownerName)
        append(ownerName.lowercased().replacingOccurrences(of: " ", with: "-"))
        return aliases
    }

    /// Keys saved for one app, trying bundle ID first and then name aliases.
    /// - Parameters:
    ///   - identities: Values from `identityAliases(bundleID:ownerName:)`.
    ///   - positions: Result of `readPositions()`.
    ///   - excluding: Keys already claimed by another item.
    /// - Returns: Matching keys, right to left.
    public static func statusKeys(
        matching identities: [String],
        in positions: [String: Int],
        excluding claimed: Set<String> = []
    ) -> [String] {
        var keys: [String] = []
        var seen = claimed
        for identity in identities {
            for key in statusKeys(forBundleID: identity, in: positions) where seen.insert(key).inserted {
                keys.append(key)
            }
        }
        return keys.sorted { (positions[$0] ?? 0, $0) < (positions[$1] ?? 0, $1) }
    }

    /// Current right-to-left order of the given keys by saved position; keys without one are left out.
    public static func currentOrder(of keys: Set<String>, positions: [String: Int]) -> [String] {
        keys.filter { positions[$0] != nil }.sorted { (positions[$0]!, $0) < (positions[$1]!, $1) }
    }

    /// Saved key a rule's folded item should use. macOS can keep a previous key after an app
    /// re-registers its status item, so several saved keys can match one rule while the folded
    /// item exposes no slot naming the live one. When the key picked by index already sits in
    /// the destination zone but another matching key does not, prefer the misplaced key:
    /// moving the indexed key would be a no-op while the real item stays folded, and moving
    /// a stale key is harmless.
    /// - Parameters:
    ///   - destination: The item's rule, or nil when unruled.
    ///   - itemIndex: Right-to-left index of the item among its app's keys.
    ///   - keys: Matching saved keys, right to left.
    ///   - positions: Result of `readPositions()`.
    ///   - anchors: BarTidy's spacer keys.
    /// - Returns: The plist key to move and read sections against, or nil when none matches.
    public static func agentKey(
        forRule destination: MenuBarSection?,
        itemIndex: Int,
        keys: [String],
        positions: [String: Int],
        anchors: ZoneAnchors
    ) -> String? {
        guard itemIndex >= 0, itemIndex < keys.count else { return nil }
        var selected = keys[itemIndex]
        if let destination,
           let selectedPosition = positions[selected],
           let selectedSection = section(ofPosition: selectedPosition, positions: positions, anchors: anchors),
           selectedSection == destination,
           let misplaced = keys.first(where: { key in
               guard let position = positions[key],
                     let keySection = section(ofPosition: position, positions: positions, anchors: anchors) else { return false }
               return keySection != destination
           }) {
            selected = misplaced
        }
        return selected
    }

    /// Moves keys to the edge of their destination zone next to the spacer they cross, like a Cmd+drag would:
    /// Shown items become the leftmost Shown item, Hidden / Always Hidden ones the rightmost of their zone.
    /// - Parameters:
    ///   - moves: Destination zone by key.
    ///   - order: Current right-to-left order, spacers included.
    ///   - anchors: BarTidy's spacer keys.
    /// - Returns: The new right-to-left order, or nil when a needed spacer is missing from `order`.
    public static func order(moving moves: [String: MenuBarSection], in order: [String], anchors: ZoneAnchors) -> [String]? {
        var result = order.filter { moves[$0] == nil }
        for (key, destination) in moves.sorted(by: { $0.key < $1.key }) {
            let anchor = destination == .alwaysHidden ? (anchors.alwaysHiddenSpacerKey ?? anchors.hiddenSpacerKey) : anchors.hiddenSpacerKey
            guard let index = result.firstIndex(of: anchor) else {
                return nil
            }
            if destination == .shown {
                result.insert(key, at: index)
            } else if destination == .hidden {
                // Overflow fillers occupy the slots immediately left of HiddenSpacer.
                // A Hidden item inserted there would sit in the visible gap and stay painted.
                var insertAt = index + 1
                while insertAt < result.count, isHiddenFillKey(result[insertAt]) {
                    insertAt += 1
                }
                if let alwaysKey = anchors.alwaysHiddenSpacerKey,
                   let alwaysIndex = result.firstIndex(of: alwaysKey),
                   insertAt > alwaysIndex {
                    insertAt = alwaysIndex
                }
                result.insert(key, at: insertAt)
            } else {
                result.insert(key, at: index + 1)
            }
        }
        return result
    }

    /// Restore just the temporary item. Never undo a concurrent reorder of other items.
    public static func restoring(_ key: String, original: [String], moved: [String],
                                 anchors: ZoneAnchors) -> [String] {
        guard let old = original.firstIndex(of: key), let index = moved.firstIndex(of: key),
              let boundary = moved.firstIndex(of: anchors.hiddenSpacerKey), index > boundary else { return moved }
        let end = anchors.alwaysHiddenSpacerKey.flatMap { moved.firstIndex(of: $0) } ?? moved.count
        guard index < end else { return moved }
        let eligible = Set(moved[(index + 1)..<end])
        var result = moved
        result.remove(at: index)
        if let next = original.dropFirst(old + 1).first(where: eligible.contains),
           let at = result.firstIndex(of: next) {
            result.insert(key, at: at)
        } else if let prior = original.prefix(old).last(where: eligible.contains),
                  let at = result.firstIndex(of: prior) {
            result.insert(key, at: at + 1)
        } else { return moved }
        return result
    }

    /// Right-to-left order for a Layout Manager draft. The toggle keeps the number of Shown items on its right.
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
            let onItsRight = shown.filter { (positions[$0] ?? Int.max) < togglePosition }.count
            shown.insert(toggleKey, at: min(onItsRight, shown.count))
        }
        var order = shown + [anchors.hiddenSpacerKey] + rightToLeft(.hidden)
        if let alwaysHiddenKey = anchors.alwaysHiddenSpacerKey {
            order += [alwaysHiddenKey] + rightToLeft(.alwaysHidden)
        } else {
            order += rightToLeft(.alwaysHidden)
        }
        var seen: Set<String> = []
        return order.filter { seen.insert($0).inserted }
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

/// Hosted menu bar metrics shared by the spacer length and tests.
public enum HostedMenuBarMetrics {
    /// Minimum gap between a hosted slot and half the screen width.
    public static let hostedHalfWidthClearance: CGFloat = 36

    /// Collapsed spacer length that stays under half of the narrowest attached display.
    /// macOS 27 drops a hosted item wider than half the screen, and a spacer sized for a wide
    /// display is dropped on a narrower secondary display, which lets Hidden items reappear there.
    public static func collapsedSpacerLength(
        screenWidths: [CGFloat],
        padding: CGFloat,
        margin: CGFloat = 8,
        maximum: CGFloat = 5_000,
        minimum: CGFloat = 12
    ) -> CGFloat {
        let narrowest = screenWidths.filter { $0 > 0 }.min() ?? 1_440
        return collapsedSpacerLength(
            forScreenWidth: narrowest,
            padding: padding,
            margin: margin,
            maximum: maximum,
            minimum: minimum
        )
    }

    /// Collapsed length that stays just under half of one display.
    public static func collapsedSpacerLength(
        forScreenWidth screenWidth: CGFloat,
        padding: CGFloat,
        margin: CGFloat = 8,
        maximum: CGFloat = 5_000,
        minimum: CGFloat = 12
    ) -> CGFloat {
        let width = screenWidth > 0 ? screenWidth : 1_440
        // A slot within a few points of half the screen can be drawn without reserving its
        // full width. The next Hidden item then paints on top of the spacer, which showed up
        // on a 1080-wide secondary display when the slot was only 8pt under half.
        let clearance = max(margin, hostedHalfWidthClearance)
        let limit = (width / 2).rounded(.down) - clearance - padding
        return min(maximum, max(minimum, limit))
    }

    /// A short second spacer that still fits on the narrowest display, left of HiddenSpacer.
    /// HiddenSpacer alone can be drawn without pushing the first Hidden item off a 1080-wide bar.
    public static func narrowOverflowFillLength(
        screenWidths: [CGFloat],
        padding: CGFloat,
        margin: CGFloat = 8,
        maximum: CGFloat = 5_000,
        minimum: CGFloat = 12
    ) -> CGFloat? {
        guard let narrowest = screenWidths.filter({ $0 > 0 }).min() else { return nil }
        let hidden = collapsedSpacerLength(
            forScreenWidth: narrowest,
            padding: padding,
            margin: margin,
            maximum: maximum,
            minimum: minimum
        )
        // Keep the second slot well under half the narrow screen, and short enough to sit
        // left of HiddenSpacer without being dropped.
        let length = min(168, max(minimum, hidden * 0.34))
        let slot = length + padding
        let half = (narrowest / 2).rounded(.down)
        guard slot <= half - hostedHalfWidthClearance else { return nil }
        return length
    }

    /// Extra collapsed spacers for displays wider than the narrowest one.
    /// A spacer sized for the narrowest display survives there, but it does not push Hidden items
    /// into overflow on a wider display. Each wider display needs its own near-half spacer, which
    /// macOS drops on narrower displays.
    public static func overflowFillLengths(
        screenWidths: [CGFloat],
        padding: CGFloat,
        margin: CGFloat = 8,
        maximum: CGFloat = 5_000,
        minimum: CGFloat = 12
    ) -> [CGFloat] {
        let widths = Array(Set(screenWidths.filter { $0 > 0 })).sorted()
        guard widths.count > 1 else { return [] }
        // Extra clearance: a fill sized exactly like the Hidden spacer can still be dropped
        // on the display it was measured for, which leaves that display unable to overflow.
        let fillMargin = max(margin + 16, hostedHalfWidthClearance)
        return widths.dropFirst().map {
            collapsedSpacerLength(
                forScreenWidth: $0,
                padding: padding,
                margin: fillMargin,
                maximum: maximum,
                minimum: minimum
            )
        }
    }

    /// Hosted `•••` replicas include system selection padding, so they are wider than the 22pt toggle.
    /// Collapsed spacers are hundreds of points; expanded spacers are about 6–12pt.
    public static func isToggleReplicaWidth(_ width: CGFloat) -> Bool {
        width >= 16 && width <= 80
    }

    /// Replaces the cached ••• replicas with the latest scan. An empty or partial scan must not keep
    /// stale frames from a previous display layout, or hover and clicks can hit the wrong screen.
    public static func refreshedToggleReplicas(previous: [CGRect], latest: [CGRect]) -> [CGRect] {
        _ = previous
        return latest
    }
}
