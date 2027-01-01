import Foundation
import BarTidyCore

/// 布局管理：图标列表、草稿编辑与应用。
extension AppState {
    // MARK: - Live Physical Ordering (WYSIWYG Baseline)

    public func orderedItems(in section: MenuBarSection, matching query: String = "") -> [MenuBarItemSnapshot] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matching = items.filter { item in
            let liveSection: MenuBarSection = (item.currentSection == .alwaysHidden && !preferences.alwaysHiddenEnabled) ? .hidden : item.currentSection
            guard liveSection == section else { return false }
            if q.isEmpty { return true }
            return item.displayName.lowercased().contains(q)
                || item.ownerName.lowercased().contains(q)
                || (item.bundleIdentifier?.lowercased().contains(q) ?? false)
        }
        return backend.leftToRight(matching, settledKeys: settledKeys)
    }

    // MARK: - Draft Edit Mode (Zero-Flicker Local Reordering + Confirm to Apply)

    public func draftItems(in section: MenuBarSection, matching query: String = "") -> [MenuBarItemSnapshot] {
        let byKey = Dictionary(items.map { ($0.identity.persistenceKey, $0) }, uniquingKeysWith: { first, _ in first })
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let keys = draftOrder[section] ?? []
        return keys.compactMap { byKey[$0] }.filter { item in
            if q.isEmpty { return true }
            return item.displayName.lowercased().contains(q)
                || item.ownerName.lowercased().contains(q)
                || (item.bundleIdentifier?.lowercased().contains(q) ?? false)
        }
    }

    /// One tile of a Layout Manager strip.
    public enum DraftEntry: Identifiable {
        case item(MenuBarItemSnapshot)
        /// macOS 27+: where icons of new apps go.
        case newItemsMarker

        public var id: String {
            switch self {
            case .item(let item): return item.id
            case .newItemsMarker: return NewItemPlacement.markerKey
            }
        }
    }

    /// Draft items plus the new-apps marker, which is left out while filtering.
    public func draftEntries(in section: MenuBarSection, matching query: String = "") -> [DraftEntry] {
        let matching = Dictionary(draftItems(in: section, matching: query).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let isFiltering = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (draftOrder[section] ?? []).compactMap { key in
            if key == NewItemPlacement.markerKey {
                return isFiltering ? nil : .newItemsMarker
            }
            return matching[key].map(DraftEntry.item)
        }
    }

    public func syncDraftFromLive(force: Bool = false) {
        // An icon from a Popup Bar click is only out for a moment: applying a draft with its current place would keep it
        // there for good. Putting it back updates the draft.
        guard force || backend.revealer.revealedItem == nil else { return }
        if hasPendingDraftChanges && !force {
            let liveKeys = Set(items.map { $0.identity.persistenceKey }).union([NewItemPlacement.markerKey])
            var updated = draftOrder
            for sec in MenuBarSection.allCases {
                updated[sec] = (updated[sec] ?? []).filter { liveKeys.contains($0) }
            }
            let existing = Set(updated.values.flatMap { $0 })
            for item in items where !existing.contains(item.identity.persistenceKey) {
                let sec: MenuBarSection = (item.currentSection == .alwaysHidden && !preferences.alwaysHiddenEnabled) ? .hidden : item.currentSection
                updated[sec, default: []].append(item.identity.persistenceKey)
            }
            draftOrder = updated
            recomputeDraftDirtyFlag()
            return
        }

        draftOrder = liveSectionOrderMap()
        hasPendingDraftChanges = false
    }

    func liveSectionOrderMap() -> [MenuBarSection: [String]] {
        var map: [MenuBarSection: [String]] = [.shown: [], .hidden: [], .alwaysHidden: []]
        for sec in MenuBarSection.allCases {
            map[sec] = orderedItems(in: sec).map { $0.identity.persistenceKey }
        }
        return backend.addingMarker(to: map)
    }

    public func moveDraftItem(key: String, toSection destination: MenuBarSection, beforeKey: String? = nil) {
        guard key == NewItemPlacement.markerKey
                || items.first(where: { $0.identity.persistenceKey == key })?.isSystemImmovable == false else {
            return
        }
        let targetSec: MenuBarSection = (destination == .alwaysHidden && !preferences.alwaysHiddenEnabled) ? .hidden : destination

        var updated = draftOrder
        for sec in MenuBarSection.allCases {
            updated[sec]?.removeAll { $0 == key }
        }
        var list = updated[targetSec] ?? []
        if let beforeKey, let idx = list.firstIndex(of: beforeKey) {
            list.insert(key, at: idx)
        } else if targetSec == .shown,
                  let firstImmovableIdx = list.firstIndex(where: { k in
                      items.first(where: { $0.identity.persistenceKey == k })?.isSystemImmovable == true
                  }) {
            list.insert(key, at: firstImmovableIdx)
        } else {
            list.append(key)
        }
        updated[targetSec] = list
        draftOrder = updated
        recomputeDraftDirtyFlag()
    }

    public func nudgeDraftItem(_ item: MenuBarItemSnapshot, in section: MenuBarSection, direction: Int) {
        guard !item.isSystemImmovable else { return }
        var list = draftOrder[section] ?? []
        let key = item.identity.persistenceKey
        guard let idx = list.firstIndex(of: key) else { return }
        let targetIdx = idx + direction
        guard targetIdx >= 0, targetIdx < list.count else { return }
        if let targetItem = items.first(where: { $0.identity.persistenceKey == list[targetIdx] }),
           targetItem.isSystemImmovable {
            return
        }
        list.remove(at: idx)
        list.insert(key, at: targetIdx)
        draftOrder[section] = list
        recomputeDraftDirtyFlag()
    }

    var spacingSkipsSystemIcons: Bool { backend.spacingSkipsSystemIcons }

    /// Nil when this macOS has no gaps between icons.
    var gapEditor: (any GapEditing)? { backend.gapEditor }

    /// Sorts a strip by name. Fixed icons, gaps and the new-apps marker keep their slots.
    public func sortDraft(in section: MenuBarSection, ascending: Bool) {
        let names = Dictionary(
            items.filter { !$0.isSystemImmovable && !$0.isGap }.map { ($0.identity.persistenceKey, $0.displayName) },
            uniquingKeysWith: { first, _ in first }
        )
        draftOrder[section] = DraftSorter.sorted(draftOrder[section] ?? [], names: names, ascending: ascending)
        recomputeDraftDirtyFlag()
    }

    /// How many more icons fit into the Shown zone with the current draft, or nil when unknown.
    public func remainingShownIcons() -> Int? {
        statusBar.statusItemLeadingEdge().flatMap { edge in
            ShownZoneRoom.remainingIcons(
                items: items, draftShown: draftOrder[.shown] ?? [], toggleFrame: backend.spacers.toggleSlotFrame, leadingEdge: edge
            )
        }
    }

    public func discardDraftChanges() {
        Task {
            await returnRevealedIcon()
            syncDraftFromLive(force: true)
        }
    }

    private func recomputeDraftDirtyFlag() {
        let live = liveSectionOrderMap()
        hasPendingDraftChanges = (live != draftOrder)
    }

    /// Commits the user's edited draft layout to the real macOS menu bar in a single minimal-diff batch.
    public func applyDraftChanges() async {
        guard !isReconciling else { return }
        await returnRevealedIcon()
        refreshPermissions()

        // 1. Persist desired rules & order.
        var updatedPrefs = preferences
        for sec in MenuBarSection.allCases {
            let keys = draftOrder[sec] ?? []
            updatedPrefs.sectionOrder[sec.rawValue] = keys
            if keys.contains(NewItemPlacement.markerKey) {
                updatedPrefs.defaultSectionForNewItems = sec
            }
            for key in keys {
                if let item = items.first(where: { $0.identity.persistenceKey == key }), !item.isSystemImmovable {
                    updatedPrefs.itemRules[key] = sec
                }
            }
        }
        preferences = updatedPrefs
        reconciler.resetAllBackoffs()

        guard permissions.accessibilityGranted else {
            log(.warning, "布局规则已保存，但尚未授予「辅助功能」权限，无法同步移动顶部菜单栏图标")
            return
        }

        await backend.applyDraft()
    }
}
