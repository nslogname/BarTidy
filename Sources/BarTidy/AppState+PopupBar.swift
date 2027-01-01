import AppKit
import BarTidyCore

/// Popup Bar 的显示，以及从中点击图标。
extension AppState {
    public func showPopupBarInstant(includingAlwaysHidden: Bool = false) {
        if items.isEmpty {
            refreshItemsOnly()
        }
        if popupPanel == nil {
            popupPanel = PopupBarPanel(appState: self)
        }
        popupShowsAlwaysHidden = includingAlwaysHidden
        isPopupBarVisible = true
        popupPanel?.show(anchoredTo: statusBar.toggleScreenFrameAppKit())

        if permissions.screenRecordingGranted {
            popupRefreshTask?.cancel()
            popupRefreshTask = Task { @MainActor [weak self] in await self?.refreshPopupIcons() }
        }
    }

    private func refreshPopupIcons() async {
        await backend.refreshPopupIcons(orderedItems(in: .hidden) + (popupShowsAlwaysHidden ? orderedItems(in: .alwaysHidden) : []))
    }

    public func hidePopupBar() {
        popupRefreshTask?.cancel()
        popupPanel?.hidePanel()
        isPopupBarVisible = false
    }

    // MARK: - Click Forwarding from Popup Bar

    public func forwardPopupClick(to item: MenuBarItemSnapshot, clickType: ForwardedClickType = .leftClick) async {
        refreshPermissions()
        guard permissions.accessibilityGranted else {
            log(.warning, "点击转发需要“辅助功能”权限，请先在设置中授权")
            PermissionManager.requestAccessibility()
            return
        }

        hidePopupBar()
        // Scheduled for the last icon; it would meet this one before its menu is open.
        returnIconTask?.cancel()
        await returnRevealedIcon()
        rememberWindowsBeforeExpansion()
        if await revealAlone(item) {
            await forwardClick(clickType, to: item)
            if preferences.collapseAfterPopupClick {
                scheduleIconReturn()
            }
            return
        }

        let needAlways = (item.currentSection == .alwaysHidden)
        statusBar.setExpanded(hidden: true, alwaysHidden: needAlways)
        syncExpansionPublishedState()

        let target = await backend.prepareClick(on: item)
        await forwardClick(clickType, to: target)

        if preferences.collapseAfterPopupClick {
            scheduleAutoCollapseIfNeeded(customDelay: Self.collapseDelayAfterPopupClick)
        }
    }

    private func forwardClick(_ clickType: ForwardedClickType, to target: MenuBarItemSnapshot) async {
        let forwarderRef = self.clickForwarder
        let bounds = statusBar.currentGeometry().screenBounds
        let liveFrame = backend.liveFrame
        let ok = await Task.detached(priority: .userInitiated) {
            forwarderRef.forwardClick(to: target, clickType: clickType, screenBounds: bounds, liveFrame: liveFrame)
        }.value

        if ok {
            log(.info, "已转发点击至 \(target.displayName)")
        } else {
            log(.warning, "无法转发点击至 \(target.displayName)（图标可能不在屏幕可视范围内）")
        }
    }

    /// Brings a single hidden icon into the menu bar while the others stay hidden.
    /// - Returns: False when that did not work, so its whole zone has to open.
    private func revealAlone(_ item: MenuBarItemSnapshot) async -> Bool {
        guard !isReconciling, !isHiddenExpanded, !isAlwaysHiddenExpanded, !item.isSystemImmovable,
              backend.canReveal(item) else { return false }
        isReconciling = true
        defer { isReconciling = false }
        let hasRoom = ShownZoneRoom.hiddenZoneFits(
            items: items.filter { $0.currentSection == .shown || $0.id == item.id },
            toggleFrame: backend.spacers.toggleSlotFrame,
            hiddenSpacerFrame: backend.spacers.hiddenSpacerWindowFrame,
            spacerWidth: 0,
            leadingEdge: backend.spacers.leadingEdge ?? 0,
            zones: [item.currentSection]
        )
        let isRevealed = await backend.revealer.reveal(item, besideToggle: !hasRoom)
        if !isRevealed {
            log(.warning, "无法单独移出 \(item.displayName)，改为展开整个分区")
        }
        return isRevealed
    }

    /// Puts the icon back once its menu or popover is closed, the cursor has left the menu bar and the user is done with
    /// its app: reading a message there is what clears a badge on the icon.
    private func scheduleIconReturn() {
        returnIconTask?.cancel()
        returnIconTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.collapseDelayAfterPopupClick))
            while !Task.isCancelled {
                guard let self, let item = self.backend.revealer.revealedItem else { return }
                if !self.isReconciling, !Self.isOwnerFrontmost(of: item), self.isMenuBarIdle {
                    await self.recaptureVisibleIcons { $0.identity == item.identity }
                    guard !Task.isCancelled, self.backend.revealer.revealedItem?.id == item.id else { return }
                    if self.isMenuBarIdle {
                        await self.returnRevealedIcon()
                    }
                }
                try? await Task.sleep(for: Self.popupPollInterval)
            }
        }
    }

    private static func isOwnerFrontmost(of item: MenuBarItemSnapshot) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        return app.processIdentifier == item.pid || app.bundleIdentifier == item.identity.ownerKey
    }

    /// Puts back icons that stayed in the bar after a click in the Popup Bar, mostly because their app quit and is running again.
    /// - Returns: Whether an icon moved.
    func returnStrayIcons(_ items: [MenuBarItemSnapshot]) async -> Bool {
        guard permissions.accessibilityGranted, isMenuBarIdle else { return false }
        let returned = await backend.revealer.returnStrays(items)
        returned.forEach { log(.info, "\($0.displayName) 已放回原分区") }
        return !returned.isEmpty
    }

    /// Puts the icon from the last Popup Bar click back into its hidden zone.
    func returnRevealedIcon() async {
        if putBackTask == nil, !isReconciling, let item = backend.revealer.revealedItem {
            isReconciling = true
            // A task of its own, so that canceling the caller does not cut it short.
            putBackTask = Task { await putBack(item) }
        }
        await putBackTask?.value
    }

    private func putBack(_ item: MenuBarItemSnapshot) async {
        defer { (isReconciling, putBackTask) = (false, nil) }
        if await !backend.revealer.putBack() {
            log(.warning, "\(item.displayName) 未能放回原分区")
        }
        if items.first(where: { $0.id == item.id })?.currentSection != item.currentSection {
            refreshItemsOnly()
        }
    }
}
