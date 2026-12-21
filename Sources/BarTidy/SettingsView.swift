import Foundation
import SwiftUI
import BarTidyCore

public struct SettingsRootView: View {
    @ObservedObject var appState: AppState
    @State private var selectedTab: Tab = .layout

    public enum Tab: String, CaseIterable, Identifiable {
        case layout
        case general
        case diagnostics

        public var id: String { rawValue }

        var icon: String {
            switch self {
            case .layout: return "square.grid.2x2"
            case .general: return "slider.horizontal.3"
            case .diagnostics: return "stethoscope"
            }
        }

        func title(lang: AppLanguage) -> String {
            switch self {
            case .layout: return L10n.text(.tabLayout, lang: lang)
            case .general: return L10n.text(.tabGeneral, lang: lang)
            case .diagnostics: return L10n.text(.tabDiagnostics, lang: lang)
            }
        }
    }

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("BarTidy")
                            .font(.title3.weight(.bold))
                        Text("v\(appState.currentVersionDisplay)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                        if case .available(let release) = appState.updateState {
                            Button {
                                selectedTab = .general
                            } label: {
                                Label("v\(release.version.description)", systemImage: "arrow.up.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text(appState.t(.appSubtitle))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $selectedTab) {
                    ForEach(Tab.allCases) { tab in
                        Label(tab.title(lang: appState.preferences.language), systemImage: tab.icon).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            Group {
                switch selectedTab {
                case .layout:
                    LayoutManagerView(appState: appState)
                case .general:
                    GeneralPreferencesView(appState: appState)
                case .diagnostics:
                    DiagnosticsView(appState: appState)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 740, minHeight: 520)
    }
}

private struct GeneralPreferencesView: View {
    @ObservedObject var appState: AppState

    @State private var isConfirmingRelaunch = false

    @State private var relaunchCandidates: [String] = []

    var body: some View {
        let lang = appState.preferences.language
        Form {
            Section(appState.t(.sectionDisplayHeading)) {
                Picker(appState.t(.labelLanguage), selection: $appState.preferences.language) {
                    Text(appState.t(.languageSystem)).tag(AppLanguage.system)
                    Divider()
                    Text("简体中文").tag(AppLanguage.zhHans)
                    Text("繁體中文").tag(AppLanguage.zhHant)
                    Text("English").tag(AppLanguage.en)
                    Text("日本語").tag(AppLanguage.ja)
                    Text("한국어").tag(AppLanguage.ko)
                }

                Picker(appState.t(.labelExpandMode), selection: $appState.preferences.expandMode) {
                    ForEach(ExpandPresentationMode.allCases) { mode in
                        Text(mode.localizedTitle(lang: lang)).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)

                Picker(appState.t(.labelIconStyle), selection: $appState.preferences.iconStyle) {
                    ForEach(MenuBarIconStyle.allCases) { style in
                        Text(style.localizedTitle(lang: lang)).tag(style)
                    }
                }
                .pickerStyle(.radioGroup)

                Toggle(appState.t(.toggleAlwaysHidden), isOn: $appState.preferences.alwaysHiddenEnabled)
                Toggle(appState.t(.toggleHoverExpand), isOn: $appState.preferences.hoverToExpand)

                if appState.preferences.expandMode == .popupBar {
                    Toggle(appState.t(.togglePopupAutoCollapse), isOn: $appState.preferences.collapseAfterPopupClick)
                } else {
                    HStack {
                        Text(appState.t(.labelAutoCollapseDelay))
                        Spacer()
                        Slider(value: $appState.preferences.autoCollapseSeconds, in: 0...30, step: 1)
                            .frame(width: 180)
                        Text(
                            appState.preferences.autoCollapseSeconds == 0
                                ? appState.t(.autoCollapseOff)
                                : appState.tf(.secondsFormat, Int(appState.preferences.autoCollapseSeconds))
                        )
                        .monospacedDigit()
                        .frame(width: 54, alignment: .trailing)
                    }
                }
            }

            Section(appState.t(.sectionIconWatchHeading)) {
                Text(appState.t(.iconWatchHelp))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !appState.permissions.accessibilityGranted || !appState.permissions.screenRecordingGranted {
                    Text(appState.t(.iconWatchNeedsPermissions))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Picker(appState.t(.labelIconWatchMode), selection: $appState.preferences.iconWatchShowMode) {
                    Text(appState.t(.iconWatchTimed)).tag(IconWatchShowMode.timed)
                    Text(appState.t(.iconWatchAlways)).tag(IconWatchShowMode.always)
                }
                .pickerStyle(.radioGroup)

                if appState.preferences.iconWatchShowMode == .timed {
                    HStack {
                        Text(appState.t(.labelIconWatchDuration))
                        Spacer()
                        Slider(
                            value: Binding(
                                get: { appState.preferences.iconWatchDurationSeconds },
                                set: { appState.preferences.iconWatchDurationSeconds = IconWatchDuration.clamp($0) }
                            ),
                            in: IconWatchDuration.minimumSeconds...IconWatchDuration.maximumSeconds,
                            step: IconWatchDuration.stepSeconds
                        )
                        .frame(width: 180)
                        Text(iconWatchDurationLabel)
                            .monospacedDigit()
                            .frame(width: 72, alignment: .trailing)
                    }
                }

                if appState.items.filter({ !$0.isSystemImmovable }).isEmpty {
                    Text(appState.t(.iconWatchEmpty))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.items.filter { !$0.isSystemImmovable }) { item in
                        Toggle(appState.watchLabel(for: item), isOn: watchBinding(for: item.identity.persistenceKey))
                    }
                }

                Button(appState.t(.btnRecaptureWatchBaseline)) {
                    Task { await appState.recaptureWatchBaselines() }
                }
                .disabled(appState.preferences.watchedItemKeys.isEmpty)
            }

            Section(appState.t(.sectionHealingHeading)) {
                Toggle(appState.t(.toggleAutoHeal), isOn: $appState.preferences.autoHealOnAppLaunch)

                Picker(appState.t(.labelDefaultNewItemSection), selection: $appState.preferences.defaultSectionForNewItems) {
                    Text(appState.t(.defaultShownRecommended)).tag(MenuBarSection.shown)
                    Text(appState.t(.defaultHiddenOption)).tag(MenuBarSection.hidden)
                }
            }

            Section(appState.t(.sectionSystemHeading)) {
                Toggle(appState.t(.toggleLaunchAtLogin), isOn: Binding(
                    get: { appState.launchAtLogin },
                    set: { appState.setLaunchAtLogin($0) }
                ))

                menuBarSpacingView
            }

            Section(appState.t(.sectionUpdatesHeading)) {
                Toggle(appState.t(.toggleAutoCheckUpdates), isOn: $appState.preferences.autoCheckForUpdates)

                HStack {
                    Text(appState.t(.labelCurrentVersion))
                    Spacer()
                    Text("v\(appState.currentVersionDisplay)")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await appState.checkForUpdates(interactive: false) }
                    } label: {
                        if case .checking = appState.updateState {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(appState.t(.updateChecking))
                            }
                        } else {
                            Text(appState.t(.btnCheckForUpdates))
                        }
                    }
                    .disabled(appState.updateState == .checking)
                }

                updateStatusView
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .onAppear { appState.refreshMenuBarSpacing() }
    }

    private var iconWatchDurationLabel: String {
        let seconds = Int(appState.preferences.iconWatchDurationSeconds.rounded())
        if seconds >= 60, seconds % 60 == 0 {
            return appState.tf(.iconWatchMinutesFormat, seconds / 60)
        }
        return appState.tf(.secondsFormat, seconds)
    }

    private func watchBinding(for key: String) -> Binding<Bool> {
        Binding(
            get: { appState.preferences.watchedItemKeys.contains(key) },
            set: { enabled in
                var keys = appState.preferences.watchedItemKeys
                if enabled {
                    if !keys.contains(key) { keys.append(key) }
                } else {
                    keys.removeAll { $0 == key }
                }
                appState.preferences.watchedItemKeys = keys
            }
        )
    }

    /// Preset picker for the status item spacing keys; a value written by another tool shows as a disabled custom row.
    @ViewBuilder
    private var menuBarSpacingView: some View {
        let overrides = appState.menuBarSpacing
        let current = MenuBarSpacingPreset.matching(overrides)
        VStack(alignment: .leading, spacing: 6) {
            Picker(appState.t(.labelMenuBarSpacing), selection: Binding<MenuBarSpacingPreset?>(
                get: { current },
                set: { preset in
                    if let preset, preset != current {
                        appState.applyMenuBarSpacing(preset)
                    }
                }
            )) {
                ForEach(MenuBarSpacingPreset.allCases) { preset in
                    Text(spacingTitle(preset)).tag(Optional(preset))
                }
                if current == nil {
                    Text(appState.tf(
                        .spacingPresetCustomFormat,
                        overrides.spacing.map(String.init) ?? appState.t(.spacingValueDefault),
                        overrides.selectionPadding.map(String.init) ?? appState.t(.spacingValueDefault)
                    ))
                    .tag(MenuBarSpacingPreset?.none)
                }
            }
            if overrides.isCramped {
                Text(appState.t(.spacingTightHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if appState.menuBarSpacingPendingRelaunch {
                Text(appState.t(.spacingPendingRelaunchNotice))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(appState.t(.btnRelaunchMenuBarApps)) {
                        relaunchCandidates = appState.menuBarAppsToRelaunch()
                        isConfirmingRelaunch = true
                    }
                    .disabled(appState.isRelaunchingMenuBarApps)
                    if appState.isRelaunchingMenuBarApps {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            if !appState.menuBarAppRelaunchFailures.isEmpty {
                Label(
                    appState.tf(.relaunchFailedFormat, appState.menuBarAppRelaunchFailures.joined(separator: ", ")),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .alert(appState.t(.relaunchConfirmTitle), isPresented: $isConfirmingRelaunch) {
            Button(appState.t(.relaunchConfirmButton)) {
                appState.relaunchMenuBarApps()
            }
            Button(appState.t(.btnCancel), role: .cancel) {}
        } message: {
            Text(appState.tf(.relaunchConfirmMessageFormat, (relaunchCandidates + ["BarTidy"]).joined(separator: ", ")))
        }
    }

    private func spacingTitle(_ preset: MenuBarSpacingPreset) -> String {
        guard let value = preset.value else {
            return preset.localizedTitle(lang: appState.preferences.language)
        }
        return "\(preset.localizedTitle(lang: appState.preferences.language)) (\(value))"
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch appState.updateState {
        case .idle, .checking:
            EmptyView()

        case .upToDate:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(appState.tf(.updateUpToDateFormat, appState.currentVersionDisplay))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .available(let release):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(Color.accentColor)
                    Text(appState.tf(.updateAvailableFormat, release.version.description))
                        .font(.subheadline.weight(.semibold))
                }
                HStack(spacing: 8) {
                    if let dmgURL = release.dmgDownloadURL {
                        Button(appState.t(.btnDownloadDMG)) {
                            appState.openURL(dmgURL)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    Button(appState.t(.btnViewReleaseNotes)) {
                        appState.openURL(release.releaseURL)
                    }
                    .controlSize(.small)
                    Button(appState.copiedBrewCommand ? appState.t(.btnCopied) : appState.t(.btnCopyBrewUpgrade)) {
                        appState.copyBrewUpgradeCommand()
                    }
                    .controlSize(.small)
                }
            }
            .padding(.vertical, 4)

        case .error(let message):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(appState.tf(.updateFailedFormat, message))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
                Button(appState.t(.btnViewReleaseNotes)) {
                    appState.openURL(appState.releasesPageURL)
                }
                .controlSize(.small)
            }
        }
    }
}

private struct DiagnosticsView: View {
    @ObservedObject var appState: AppState

    private let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                PermissionCard(
                    title: appState.t(.permAccessibilityTitle),
                    detail: appState.t(.permAccessibilityDetail),
                    grantedLabel: appState.t(.permGranted),
                    notGrantedLabel: appState.t(.permNotGranted),
                    buttonTitle: appState.t(.btnOpenSystemSettings),
                    granted: appState.permissions.accessibilityGranted,
                    onRequest: {
                        PermissionManager.requestAccessibility()
                        PermissionManager.openAccessibilitySettings()
                    }
                )

                PermissionCard(
                    title: appState.t(.permScreenRecordingTitle),
                    detail: appState.t(.permScreenRecordingDetail),
                    grantedLabel: appState.t(.permGranted),
                    notGrantedLabel: appState.t(.permNotGranted),
                    buttonTitle: appState.t(.btnOpenSystemSettings),
                    granted: appState.permissions.screenRecordingGranted,
                    onRequest: {
                        PermissionManager.requestScreenRecording()
                        PermissionManager.openScreenRecordingSettings()
                    }
                )
            }

            HStack {
                Text(appState.t(.logsHeading))
                    .font(.headline)
                Spacer()
                Button(appState.t(.btnRefreshPermissions)) {
                    appState.refreshPermissions()
                }
                Button(appState.t(.btnRunSelfHeal)) {
                    Task { await appState.rescueAllIconsNow() }
                }
                .buttonStyle(.borderedProminent)
            }

            List(appState.diagnosticLogs) { entry in
                HStack(alignment: .top, spacing: 8) {
                    Text(timeFormatter.string(from: entry.timestamp))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    levelTag(entry.level)
                    Text(entry.message)
                        .font(.system(size: 12))
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(16)
        .onAppear {
            appState.refreshPermissions()
        }
    }

    private func levelTag(_ level: DiagnosticEvent.Level) -> some View {
        let (label, color): (String, Color) = {
            switch level {
            case .info: return ("INFO", .secondary)
            case .healed: return ("HEALED", .green)
            case .warning: return ("WARN", .orange)
            case .error: return ("ERR", .red)
            }
        }()
        return Text(label)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }
}

private struct PermissionCard: View {
    let title: String
    let detail: String
    let grantedLabel: String
    let notGrantedLabel: String
    let buttonTitle: String
    let granted: Bool
    let onRequest: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: granted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .foregroundStyle(granted ? .green : .orange)
                    .font(.title3)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(granted ? grantedLabel : notGrantedLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(granted ? .green : .orange)
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            if !granted {
                Button(buttonTitle, action: onRequest)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.18), lineWidth: 1))
        )
    }
}
