import SwiftUI
import AppKit
import BarTidyCore

/// 布局页：在草稿里拖动图标，点「确定应用」后才一次性改动真正的菜单栏。
struct LayoutPane: View {
    private enum OptionsTab {
        case options
        case gaps
    }

    @ObservedObject var appState: AppState
    @State private var searchText = ""
    @State private var isRefreshingPreviews = false
    @State private var draggingItemKey: String?
    @State private var optionsTab: OptionsTab = .options

    private var showsApplyBar: Bool {
        appState.hasPendingDraftChanges || appState.applyProgressText != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                notices
                ForEach(zones, id: \.self) { section in
                    MenuBarStripZone(
                        section: section,
                        entries: appState.draftEntries(in: section, matching: searchText),
                        appState: appState,
                        draggingItemKey: $draggingItemKey
                    )
                }
                hint
                optionsSection
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsApplyBar {
                ApplyBar(appState: appState)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: showsApplyBar)
        .navigationSubtitle(appState.tf(.footerTotalCountFormat, appState.items.filter { !$0.isGap }.count))
        .searchable(text: $searchText, placement: .toolbar, prompt: appState.t(.filterPlaceholder))
        .toolbar { toolbarButtons }
        .onAppear(perform: refreshOnForeground)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshOnForeground()
        }
    }

    private var zones: [MenuBarSection] {
        appState.preferences.alwaysHiddenEnabled ? [.shown, .hidden, .alwaysHidden] : [.shown, .hidden]
    }

    private func refreshOnForeground() {
        let hadScreenRecording = appState.permissions.screenRecordingGranted
        appState.refreshPermissions()
        appState.refreshMenuBarSpacing()
        let lacksCaptures = !hadScreenRecording || appState.itemIcons.values.allSatisfy { !$0.isLiveMenuBarCapture }
        if appState.needsFullScan || (appState.permissions.screenRecordingGranted && lacksCaptures) {
            refreshPreviews()
        } else {
            appState.refreshItemsOnly()
        }
    }

    private func refreshPreviews() {
        guard !isRefreshingPreviews else { return }
        isRefreshingPreviews = true
        Task {
            await appState.refreshWithPreviews()
            isRefreshingPreviews = false
        }
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbarButtons: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                appState.refreshPermissions()
                refreshPreviews()
            } label: {
                Label(appState.t(isRefreshingPreviews ? .capturingIcons : .refreshIcons), systemImage: "arrow.clockwise")
            }
            .help(appState.t(.refreshIcons))
            .disabled(isRefreshingPreviews || appState.isReconciling)
        }
    }

    // MARK: - 提醒

    @ViewBuilder
    private var notices: some View {
        let permissions = appState.permissions
        if !permissions.screenRecordingGranted || !permissions.canArrangeIcons {
            NoticeBar(symbolName: "lock.shield") {
                if !permissions.screenRecordingGranted {
                    Text(appState.t(.permBannerScreenRecording))
                }
                if !permissions.accessibilityGranted {
                    Text(appState.t(.permBannerAccessibility))
                }
                if !permissions.layoutAccessGranted {
                    Text(appState.t(.permLayoutDetail))
                }
            } actions: {
                if !permissions.screenRecordingGranted {
                    Button(appState.t(.btnGrantScreenRecording)) {
                        PermissionManager.requestScreenRecording()
                        PermissionManager.openScreenRecordingSettings()
                    }
                }
                if !permissions.accessibilityGranted {
                    Button(appState.t(.btnGrantAccessibility)) {
                        PermissionManager.requestAccessibility()
                        PermissionManager.openAccessibilitySettings()
                    }
                }
                if !permissions.layoutAccessGranted {
                    Button(appState.t(.btnAllowAccess)) {
                        Task { await appState.requestLayoutAccess() }
                    }
                }
            }
        }
        // 间距太小时图标相贴，截出的预览会带上旁边图标的边缘。
        if appState.menuBarSpacing.isCramped && appState.preferences.iconStyle == .captured {
            NoticeBar(symbolName: "exclamationmark.triangle.fill") {
                Text(appState.t(.spacingPreviewBleedHint))
            } actions: {
                Button(appState.t(.btnRestoreSpacingDefaults)) { appState.restoreMenuBarSpacingDefaults() }
            }
        }
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(appState.t(.footerDefaultHint))
            // 只有 macOS 27 有「新应用默认」标记。
            if appState.draftOrder.values.contains(where: { $0.contains(NewItemPlacement.markerKey) }) {
                Text(appState.t(.newAppsBadgeHint))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.top, -8)
    }

    // MARK: - 选项

    @ViewBuilder
    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if appState.gapEditor != nil {
                Picker("", selection: $optionsTab) {
                    Text(appState.t(.layoutOptionsTitle)).tag(OptionsTab.options)
                    Text(appState.t(.gapsTitle)).tag(OptionsTab.gaps)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            } else {
                Text(appState.t(.layoutOptionsTitle))
                    .font(.headline)
            }
            SettingsCard {
                if appState.gapEditor != nil && optionsTab == .gaps {
                    GapSettingsView(appState: appState)
                        .padding(12)
                } else {
                    SettingsToggleRow(title: appState.t(.toggleAlwaysHidden), isOn: $appState.preferences.alwaysHiddenEnabled)
                    Divider().padding(.horizontal, 12)
                    SettingsToggleRow(
                        title: appState.t(.toggleExpandWhileDragging), hint: appState.t(.toggleExpandWhileDraggingHint),
                        isOn: $appState.preferences.expandsWhileDragging
                    )
                    Divider().padding(.horizontal, 12)
                    SettingsToggleRow(
                        title: appState.t(.toggleZoneDividers), hint: appState.t(.toggleZoneDividersHint),
                        isOn: $appState.preferences.showsZoneDividers
                    )
                }
            }
        }
    }
}

/// 有未应用的改动时浮在页面底部。
private struct ApplyBar: View {
    private static let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    @ObservedObject var appState: AppState

    var body: some View {
        HStack(spacing: 10) {
            if let progress = appState.applyProgressText {
                ProgressView()
                    .controlSize(.small)
                Text(progress)
            } else {
                Image(systemName: "pencil.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                Text(appState.t(.footerDraftPending))
            }
            Spacer(minLength: 12)
            Button(appState.t(.buttonRevert)) { appState.discardDraftChanges() }
                .disabled(appState.isReconciling)
            Button(appState.t(.buttonApply)) {
                Task { await appState.applyDraftChanges() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(appState.isReconciling)
        }
        .controlSize(.large)
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Self.shape)
        .overlay(Self.shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}
