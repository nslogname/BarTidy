import SwiftUI
import BarTidyCore

/// 通用页：语言、启动、新图标和图标间距。
struct GeneralPane: View {
    @ObservedObject var appState: AppState
    @State private var isConfirmingRelaunch = false
    @State private var relaunchCandidates: [String] = []

    var body: some View {
        Form {
            Section {
                Picker(appState.t(.labelLanguage), selection: $appState.preferences.language) {
                    Text(appState.t(.languageSystem)).tag(AppLanguage.system)
                    Divider()
                    Text("简体中文").tag(AppLanguage.zhHans)
                    Text("繁體中文").tag(AppLanguage.zhHant)
                    Text("English").tag(AppLanguage.en)
                    Text("日本語").tag(AppLanguage.ja)
                    Text("한국어").tag(AppLanguage.ko)
                }
                Toggle(appState.t(.toggleLaunchAtLogin), isOn: Binding(
                    get: { appState.launchAtLogin },
                    set: { appState.setLaunchAtLogin($0) }
                ))
            }

            Section(appState.t(.sectionHealingHeading)) {
                Toggle(appState.t(.toggleAutoHeal), isOn: $appState.preferences.autoHealOnAppLaunch)
                Picker(appState.t(.labelDefaultNewItemSection), selection: Binding(
                    get: { appState.preferences.newItemsSection },
                    set: { appState.preferences.defaultSectionForNewItems = $0 }
                )) {
                    Text(appState.t(.defaultShownRecommended)).tag(MenuBarSection.shown)
                    Text(appState.t(.defaultHiddenOption)).tag(MenuBarSection.hidden)
                    if appState.preferences.alwaysHiddenEnabled {
                        Text(MenuBarSection.alwaysHidden.localizedTitle(lang: appState.preferences.language)).tag(MenuBarSection.alwaysHidden)
                    }
                }
            }

            Section {
                menuBarSpacingView
            }
        }
        .formStyle(.grouped)
        .onAppear { appState.refreshMenuBarSpacing() }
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
            if appState.spacingSkipsSystemIcons {
                Text(appState.t(.spacingSystemItemsHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
}
