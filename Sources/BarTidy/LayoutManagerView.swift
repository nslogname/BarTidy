import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BarTidyCore

/// Draft-mode Menu Bar Strip layout editor:
/// - Dragging reorders items LIVE in memory with spring animations (zero menu bar flicker!).
/// - Clicking "确定应用" commits the minimal-diff batch to the real macOS menu bar in one pass.
public struct LayoutManagerView: View {
    @ObservedObject var appState: AppState
    @State private var searchText: String = ""
    @State private var isRefreshingPreviews: Bool = false
    @State private var hoveredItem: MenuBarItemSnapshot?
    @State private var draggingItemKey: String?
    @State private var settingsTab: SettingsTab = .options

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar

            if !appState.permissions.screenRecordingGranted || !appState.permissions.canArrangeIcons {
                permissionsNoticeBar
            }

            if appState.menuBarSpacing.isCramped && appState.preferences.iconStyle == .captured {
                spacingNoticeBar
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    MenuBarStripZone(
                        section: .shown,
                        entries: appState.draftEntries(in: .shown, matching: searchText),
                        appState: appState,
                        hoveredItem: $hoveredItem,
                        draggingItemKey: $draggingItemKey
                    )

                    MenuBarStripZone(
                        section: .hidden,
                        entries: appState.draftEntries(in: .hidden, matching: searchText),
                        appState: appState,
                        hoveredItem: $hoveredItem,
                        draggingItemKey: $draggingItemKey
                    )

                    if appState.preferences.alwaysHiddenEnabled {
                        MenuBarStripZone(
                            section: .alwaysHidden,
                            entries: appState.draftEntries(in: .alwaysHidden, matching: searchText),
                            appState: appState,
                            hoveredItem: $hoveredItem,
                            draggingItemKey: $draggingItemKey
                        )
                    }

                    settingsSection
                }
                .padding(.bottom, 8)
            }

            footerInspectorBar
        }
        .padding(18)
        .onAppear {
            refreshOnForeground()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshOnForeground()
        }
    }

    private func refreshOnForeground() {
        let prevSR = appState.permissions.screenRecordingGranted
        appState.refreshPermissions()
        appState.refreshMenuBarSpacing()
        if appState.needsFullScan || (appState.permissions.screenRecordingGranted && (!prevSR || appState.itemIcons.values.allSatisfy { !$0.isLiveMenuBarCapture })) {
            Task {
                isRefreshingPreviews = true
                await appState.refreshWithPreviews()
                isRefreshingPreviews = false
            }
        } else {
            appState.refreshItemsOnly()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(appState.t(.layoutHeaderTitle))
                    .font(.headline)
                Text(appState.t(.layoutHeaderSubtitle))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(appState.t(.filterPlaceholder), text: $searchText)
                    .textFieldStyle(.plain)
                    .frame(width: 96)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .controlBackgroundColor)))

            Button {
                guard !isRefreshingPreviews else { return }
                isRefreshingPreviews = true
                Task {
                    appState.refreshPermissions()
                    await appState.refreshWithPreviews()
                    isRefreshingPreviews = false
                }
            } label: {
                Label(
                    isRefreshingPreviews ? appState.t(.capturingIcons) : appState.t(.refreshIcons),
                    systemImage: "arrow.clockwise"
                )
            }
            .disabled(isRefreshingPreviews || appState.isReconciling)

            Button {
                Task { await appState.rescueAllIconsNow() }
            } label: {
                Label(appState.t(.rescueNow), systemImage: "lifepreserver")
            }
            .disabled(appState.isReconciling)
        }
    }

    private var permissionsNoticeBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .foregroundStyle(.orange)
                .font(.title3)

            VStack(alignment: .leading, spacing: 2) {
                if !appState.permissions.screenRecordingGranted {
                    Text(appState.t(.permBannerScreenRecording))
                        .font(.caption.weight(.medium))
                }
                if !appState.permissions.accessibilityGranted {
                    Text(appState.t(.permBannerAccessibility))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !appState.permissions.layoutAccessGranted {
                    Text(appState.t(.permLayoutDetail))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if !appState.permissions.screenRecordingGranted {
                Button(appState.t(.btnGrantScreenRecording)) {
                    PermissionManager.requestScreenRecording()
                    PermissionManager.openScreenRecordingSettings()
                }
                .controlSize(.small)
            }
            if !appState.permissions.accessibilityGranted {
                Button(appState.t(.btnGrantAccessibility)) {
                    PermissionManager.requestAccessibility()
                    PermissionManager.openAccessibilitySettings()
                }
                .controlSize(.small)
            }
            if !appState.permissions.layoutAccessGranted {
                Button(appState.t(.btnAllowAccess)) {
                    Task { await appState.requestLayoutAccess() }
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.orange.opacity(0.11))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.28), lineWidth: 1))
        )
    }

    /// Custom spacing makes glyphs touch, so previews cropped from the menu bar carry neighbor edges.
    private var spacingNoticeBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.title3)

            Text(appState.t(.spacingPreviewBleedHint))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button(appState.t(.btnRestoreSpacingDefaults)) {
                appState.restoreMenuBarSpacingDefaults()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.orange.opacity(0.11))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.28), lineWidth: 1))
        )
    }

    private enum SettingsTab {
        case options
        case gaps
    }

    @ViewBuilder
    private var settingsSection: some View {
        if appState.gapEditor != nil {
            Picker("", selection: $settingsTab) {
                Text(appState.t(.layoutOptionsTitle)).tag(SettingsTab.options)
                Text(appState.t(.gapsTitle)).tag(SettingsTab.gaps)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        } else {
            Text(appState.t(.layoutOptionsTitle))
                .font(.system(size: 14, weight: .semibold))
        }
        if appState.gapEditor != nil && settingsTab == .gaps {
            GapSettingsView(appState: appState)
        } else {
            optionsSection
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(appState.t(.toggleAlwaysHidden), isOn: $appState.preferences.alwaysHiddenEnabled)
            Toggle(isOn: $appState.preferences.expandsWhileDragging) {
                Text(appState.t(.toggleExpandWhileDragging))
                Text(appState.t(.toggleExpandWhileDraggingHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle(isOn: $appState.preferences.showsZoneDividers) {
                Text(appState.t(.toggleZoneDividers))
                Text(appState.t(.toggleZoneDividersHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footerInspectorBar: some View {
        HStack(spacing: 10) {
            if let progress = appState.applyProgressText {
                ProgressView()
                    .controlSize(.small)
                Text(progress)
                    .font(.caption.weight(.medium))
            } else if let hovered = hoveredItem {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                Text(hovered.displayName)
                    .font(.caption.weight(.semibold))
                if let bundle = hovered.bundleIdentifier {
                    Text("· \(bundle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if hovered.isSystemImmovable {
                    Text(appState.t(.footerSystemFixed))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } else if appState.hasPendingDraftChanges {
                Image(systemName: "pencil.circle.fill")
                    .foregroundStyle(Color.accentColor)
                Text(appState.t(.footerDraftPending))
                    .font(.caption)
                    .foregroundStyle(.primary)
            } else {
                Image(systemName: "hand.draw")
                    .foregroundStyle(.tertiary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.t(.footerDefaultHint))
                    // Only macOS 27 has the marker this explains.
                    if appState.draftOrder.values.contains(where: { $0.contains(NewItemPlacement.markerKey) }) {
                        Text(appState.t(.newAppsBadgeHint))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if appState.hasPendingDraftChanges {
                Button(appState.t(.buttonRevert)) {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        appState.discardDraftChanges()
                    }
                }
                .controlSize(.regular)
                .disabled(appState.isReconciling)

                Button(appState.t(.buttonApply)) {
                    Task { await appState.applyDraftChanges() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(appState.isReconciling)
            } else {
                Text(appState.tf(.footerTotalCountFormat, appState.items.filter { !$0.isGap }.count))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(height: 32)
        .padding(.horizontal, 4)
    }
}

/// Simulated menu bar strip with live spring-animated drag reordering via DropDelegate.
private struct MenuBarStripZone: View {
    let section: MenuBarSection
    let entries: [AppState.DraftEntry]
    @ObservedObject var appState: AppState
    @Binding var hoveredItem: MenuBarItemSnapshot?
    @Binding var draggingItemKey: String?

    @State private var isStripHoveringDrop = false

    private var itemCount: Int {
        entries.filter { entry in
            if case .item(let item) = entry { return !item.isGap }
            return false
        }.count
    }

    private var stripBackground: Color {
        Color(nsColor: NSColor(calibratedRed: 0.19, green: 0.34, blue: 0.40, alpha: 0.92))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(section.localizedTitle(lang: appState.preferences.language))
                    .font(.system(size: 14, weight: .semibold))
                Text("(\(itemCount))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if section == .shown, let room = appState.remainingShownIcons() {
                    Text("· " + (room > 0 ? appState.tf(.shownRoomFormat, room) : appState.t(.shownRoomFull)))
                        .font(.caption)
                        .foregroundStyle(room > 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                        .help(appState.t(.shownRoomHint))
                }
                Spacer()
                Text(section.localizedSubtitle(lang: appState.preferences.language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                sortMenu
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    if entries.isEmpty {
                        Text(appState.t(.dropHerePlaceholder))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.horizontal, 14)
                    } else {
                        ForEach(entries) { entry in
                            tile(for: entry)
                                .onDrag {
                                    guard !isImmovable(entry) else { return NSItemProvider() }
                                    draggingItemKey = entry.id
                                    return NSItemProvider(object: entry.id as NSString)
                                }
                                .onDrop(
                                    of: [UTType.text],
                                    delegate: LiveItemReorderDelegate(
                                        targetKey: entry.id,
                                        isTargetImmovable: isImmovable(entry),
                                        targetSection: section,
                                        appState: appState,
                                        draggingItemKey: $draggingItemKey
                                    )
                                )
                        }
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .animation(.spring(response: 0.22, dampingFraction: 0.84), value: entries.map(\.id))
            }
            .frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(stripBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(isStripHoveringDrop ? Color.cyan : Color.white.opacity(0.14), lineWidth: isStripHoveringDrop ? 2 : 1)
                    )
            )
            .onDrop(
                of: [UTType.text],
                delegate: StripContainerDropDelegate(
                    targetSection: section,
                    appState: appState,
                    draggingItemKey: $draggingItemKey,
                    isHovering: $isStripHoveringDrop
                )
            )
        }
    }

    private var sortMenu: some View {
        Menu {
            Button(appState.t(.sortAscending)) { sort(ascending: true) }
            Button(appState.t(.sortDescending)) { sort(ascending: false) }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(appState.t(.sortMenuHint))
        .disabled(itemCount < 2 || appState.isReconciling)
    }

    private func sort(ascending: Bool) {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            appState.sortDraft(in: section, ascending: ascending)
        }
    }

    private func isImmovable(_ entry: AppState.DraftEntry) -> Bool {
        if case .item(let item) = entry {
            return item.isSystemImmovable
        }
        return false
    }

    @ViewBuilder
    private func tile(for entry: AppState.DraftEntry) -> some View {
        switch entry {
        case .item(let item) where item.isGap:
            if let gap = appState.preferences.gaps.first(where: { $0.persistenceKey == entry.id }) {
                GapTile(
                    gap: gap,
                    language: appState.preferences.language,
                    isDragging: draggingItemKey == entry.id,
                    alwaysHiddenEnabled: appState.preferences.alwaysHiddenEnabled,
                    onMoveTo: { move(entry.id, to: $0) },
                    onRemove: { appState.gapEditor?.removeGap(gap) }
                )
            }
        case .item(let item):
            MenuBarStripIconTile(
                item: item,
                section: section,
                language: appState.preferences.language,
                icon: appState.displayIcon(for: item),
                isDragging: draggingItemKey == item.identity.persistenceKey,
                alwaysHiddenEnabled: appState.preferences.alwaysHiddenEnabled,
                onHoverChanged: { inside in
                    if inside {
                        hoveredItem = item
                    } else if hoveredItem?.id == item.id {
                        hoveredItem = nil
                    }
                },
                onMoveTo: { move(item.identity.persistenceKey, to: $0) },
                onNudge: { dir in
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
                        appState.nudgeDraftItem(item, in: section, direction: dir)
                    }
                }
            )
        case .newItemsMarker:
            NewItemsMarkerTile(
                title: appState.t(.newAppsBadge),
                hint: appState.t(.newAppsBadgeHint),
                language: appState.preferences.language,
                isDragging: draggingItemKey == entry.id,
                alwaysHiddenEnabled: appState.preferences.alwaysHiddenEnabled,
                onMoveTo: { move(entry.id, to: $0) }
            )
        }
    }

    private func move(_ key: String, to destination: MenuBarSection) {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            appState.moveDraftItem(key: key, toSection: destination, beforeKey: nil)
        }
    }
}

/// Draggable placeholder for icons of apps BarTidy has not seen yet.
private struct NewItemsMarkerTile: View {
    let title: String
    let hint: String
    let language: AppLanguage
    let isDragging: Bool
    let alwaysHiddenEnabled: Bool
    let onMoveTo: (MenuBarSection) -> Void

    var body: some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.purple.opacity(0.85)))
            .opacity(isDragging ? 0.35 : 1)
            .help(hint)
            .contextMenu {
                Button(L10n.text(.menuMoveToShown, lang: language)) { onMoveTo(.shown) }
                Button(L10n.text(.menuMoveToHidden, lang: language)) { onMoveTo(.hidden) }
                if alwaysHiddenEnabled {
                    Button(L10n.text(.menuMoveToAlwaysHidden, lang: language)) { onMoveTo(.alwaysHidden) }
                }
            }
    }
}

/// Live spring-animated reorder delegate: moves the dragged icon smoothly as soon as pointer enters another icon!
@MainActor
private struct LiveItemReorderDelegate: DropDelegate {
    let targetKey: String
    let isTargetImmovable: Bool
    let targetSection: MenuBarSection
    let appState: AppState
    @Binding var draggingItemKey: String?

    func dropEntered(info: DropInfo) {
        guard let draggedKey = draggingItemKey,
              draggedKey != targetKey else {
            return
        }
        // Don't reorder to the right of immovable system items (Clock/Control Center).
        let currentList = appState.draftOrder[targetSection] ?? []

        withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
            if let fromIdx = currentList.firstIndex(of: draggedKey),
               let toIdx = currentList.firstIndex(of: targetKey) {
                // Same section live swap/slide
                if isTargetImmovable && fromIdx < toIdx {
                    return
                }
                var updated = currentList
                updated.remove(at: fromIdx)
                updated.insert(draggedKey, at: toIdx)
                appState.draftOrder[targetSection] = updated
                appState.hasPendingDraftChanges = true
            } else {
                // Cross-section live entry: place directly before the hovered icon
                appState.moveDraftItem(key: draggedKey, toSection: targetSection, beforeKey: targetKey)
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingItemKey = nil
        return true
    }
}

/// Handles dropping onto empty space inside a strip container.
@MainActor
private struct StripContainerDropDelegate: DropDelegate {
    let targetSection: MenuBarSection
    let appState: AppState
    @Binding var draggingItemKey: String?
    @Binding var isHovering: Bool

    func dropEntered(info: DropInfo) {
        isHovering = true
        guard let draggedKey = draggingItemKey else { return }
        let currentList = appState.draftOrder[targetSection] ?? []
        if !currentList.contains(draggedKey) {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
                appState.moveDraftItem(key: draggedKey, toSection: targetSection, beforeKey: nil)
            }
        }
    }

    func dropExited(info: DropInfo) {
        isHovering = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        isHovering = false
        draggingItemKey = nil
        return true
    }
}

private struct MenuBarStripIconTile: View {
    let item: MenuBarItemSnapshot
    let section: MenuBarSection
    let language: AppLanguage
    let icon: CapturedMenuItemIcon?
    let isDragging: Bool
    let alwaysHiddenEnabled: Bool
    let onHoverChanged: (Bool) -> Void
    let onMoveTo: (MenuBarSection) -> Void
    let onNudge: (Int) -> Void

    @State private var isHovered = false

    private var displayWidth: CGFloat {
        guard let icon else { return 24 }
        if icon.isLiveMenuBarCapture {
            let ratio = icon.logicalSize.width / max(icon.logicalSize.height, 1)
            let h: CGFloat = 30
            return max(20, min(220, h * ratio))
        }
        return 24
    }

    private var displayHeight: CGFloat {
        guard let icon else { return 22 }
        return icon.isLiveMenuBarCapture ? 30 : 22
    }

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon.image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: displayWidth, height: displayHeight)
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "app.dashed")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 20, height: 20)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovered ? Color.white.opacity(0.24) : Color.clear)
        )
        .opacity(isDragging ? 0.35 : (item.isSystemImmovable ? 0.78 : 1.0))
        .scaleEffect(isDragging ? 0.92 : 1.0)
        .onHover { inside in
            isHovered = inside
            onHoverChanged(inside)
        }
        .help("\(item.displayName)\(item.isSystemImmovable ? L10n.text(.tooltipSystemFixed, lang: language) : L10n.text(.tooltipDraggable, lang: language))")
        .contextMenu {
            Text(item.displayName)
            Divider()
            if item.isSystemImmovable {
                Text(L10n.text(.menuSystemFixed, lang: language))
            } else {
                Button(L10n.text(.menuNudgeLeft, lang: language)) { onNudge(-1) }
                Button(L10n.text(.menuNudgeRight, lang: language)) { onNudge(1) }
                Divider()
                Button(L10n.text(.menuMoveToShown, lang: language)) { onMoveTo(.shown) }
                Button(L10n.text(.menuMoveToHidden, lang: language)) { onMoveTo(.hidden) }
                if alwaysHiddenEnabled {
                    Button(L10n.text(.menuMoveToAlwaysHidden, lang: language)) { onMoveTo(.alwaysHidden) }
                }
            }
        }
    }
}
