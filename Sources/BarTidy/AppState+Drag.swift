import AppKit
import BarTidyCore

/// 用户在菜单栏里 ⌘ 拖动图标。
extension AppState {
    // MARK: - ⌘-Dragging Icons in the Menu Bar

    /// Reveals every zone so the icon can be dropped into any of them.
    func menuBarDragBegan() {
        // Our own moves are ⌘-drags too.
        guard !isReconciling else { return }
        let hidden = isHiddenExpanded || preferences.expandsWhileDragging
        let alwaysHidden = isAlwaysHiddenExpanded || (preferences.expandsWhileDragging && preferences.alwaysHiddenEnabled)
        backend.dragBegan(opensZones: hidden || alwaysHidden)
        guard hidden || alwaysHidden else { return }
        isMenuBarDragActive = true
        dragSettleTask?.cancel()
        autoCollapseTask?.cancel()
        if isPopupBarVisible {
            hidePopupBar()
        }
        rememberWindowsBeforeExpansion()
        if expansionBeforeDrag == nil {
            expansionBeforeDrag = (isHiddenExpanded, isAlwaysHiddenExpanded)
        }
        // The spacers must be there, or the side an icon is dropped on means nothing.
        statusBar.setExpanded(hidden: hidden, alwaysHidden: alwaysHidden, forMovingAnchor: true)
        syncExpansionPublishedState()
        backend.zonesOpened()
    }

    func menuBarDragEnded() {
        guard isMenuBarDragActive else { return }
        isMenuBarDragActive = false
        dragSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.dragSettleDelay)
            guard let self, !Task.isCancelled else { return }
            self.backend.revealer.forgetIfMovedByUser()
            await self.returnRevealedIcon()
            if !self.isReconciling {
                self.saveManualMoves()
            }
            self.backend.dragEnded()
            guard let before = self.expansionBeforeDrag else { return }
            if before.hidden {
                self.setExpansionState(hidden: true, alwaysHidden: before.alwaysHidden)
                self.scheduleAutoCollapseIfNeeded()
            } else {
                // Stays open for another drag while the cursor is on the bar, even with auto-collapse off.
                self.scheduleAutoCollapseIfNeeded(customDelay: Self.collapseDelayAfterDrag)
            }
        }
    }

    /// Makes the zone an icon was dropped in its rule.
    private func saveManualMoves() {
        let previous = Dictionary(items.map { ($0.identity.persistenceKey, $0.currentSection) }, uniquingKeysWith: { first, _ in first })
        let scanned = backend.scan()
        let rules = backend.tellsZonesReliably ? ManualMoves.rules(items: scanned, previous: previous, preferences: preferences) : [:]
        if !rules.isEmpty {
            preferences.itemRules.merge(rules) { _, new in new }
            for item in scanned {
                if let section = rules[item.identity.persistenceKey] {
                    log(.info, "已记住手动移动：\(item.displayName) → \(section.displayTitle)")
                }
            }
        }
        backend.dropSaved(present: scanned)
        items = scanned
        syncDraftFromLive(force: false)
    }
}
