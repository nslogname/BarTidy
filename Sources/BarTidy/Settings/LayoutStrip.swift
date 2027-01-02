import SwiftUI
import UniformTypeIdentifiers
import BarTidyCore

/// Simulated menu bar strip with live spring-animated drag reordering via DropDelegate.
struct MenuBarStripZone: View {
    let section: MenuBarSection
    let entries: [AppState.DraftEntry]
    @ObservedObject var appState: AppState
    @Binding var draggingItemKey: String?

    @State private var isStripHoveringDrop = false

    private var itemCount: Int {
        entries.filter { entry in
            if case .item(let item) = entry { return !item.isGap }
            return false
        }.count
    }

    private static let stripShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    private static let stripHeight: CGFloat = 52

    /// 图标预览是白色的，所以两种外观下都用深色底。
    private static let stripFill = LinearGradient(
        colors: [Color(red: 0.21, green: 0.22, blue: 0.26), Color(red: 0.14, green: 0.15, blue: 0.18)],
        startPoint: .top, endPoint: .bottom
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Text(section.localizedTitle(lang: appState.preferences.language))
                    .font(.headline)
                Text("\(itemCount)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(.quaternary))
                if section == .shown, let room = appState.remainingShownIcons() {
                    Text(room > 0 ? appState.tf(.shownRoomFormat, room) : appState.t(.shownRoomFull))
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
                .frame(minHeight: Self.stripHeight)
                .animation(.spring(response: 0.22, dampingFraction: 0.84), value: entries.map(\.id))
            }
            .frame(maxWidth: .infinity, minHeight: Self.stripHeight, maxHeight: Self.stripHeight)
            .clipShape(Self.stripShape)
            .background(Self.stripShape.fill(Self.stripFill).shadow(color: .black.opacity(0.14), radius: 5, y: 2))
            .overlay(
                Self.stripShape
                    .strokeBorder(isStripHoveringDrop ? Color.accentColor : Color.white.opacity(0.1), lineWidth: isStripHoveringDrop ? 2 : 1)
                    .allowsHitTesting(false)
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
                .imageScale(.small)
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
            .background(Capsule().fill(Color.indigo.gradient))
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
    let onMoveTo: (MenuBarSection) -> Void
    let onNudge: (Int) -> Void

    @State private var isHovered = false

    private var tooltip: String {
        let name = item.displayName + L10n.text(item.isSystemImmovable ? .tooltipSystemFixed : .tooltipDraggable, lang: language)
        return item.bundleIdentifier.map { "\(name)\n\($0)" } ?? name
    }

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
                .fill(isHovered ? Color.white.opacity(0.18) : Color.clear)
        )
        .opacity(isDragging ? 0.35 : (item.isSystemImmovable ? 0.78 : 1.0))
        .scaleEffect(isDragging ? 0.92 : 1.0)
        .onHover { isHovered = $0 }
        .help(tooltip)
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
