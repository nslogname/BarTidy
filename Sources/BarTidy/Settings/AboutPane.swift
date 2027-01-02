import SwiftUI
import BarTidyCore

/// 关于页：版本、更新和项目链接。
struct AboutPane: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 72, height: 72)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("BarTidy")
                            .font(.system(size: 22, weight: .bold))
                        Text("\(appState.t(.labelCurrentVersion)) v\(appState.currentVersionString)")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(appState.t(.appSubtitle))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }

            Section(appState.t(.sectionUpdatesHeading)) {
                Toggle(appState.t(.toggleAutoCheckUpdates), isOn: $appState.preferences.autoCheckForUpdates)
                HStack {
                    updateStatus
                    Spacer()
                    Button(appState.t(.btnCheckForUpdates)) {
                        Task { await appState.checkForUpdates(from: .settings) }
                    }
                    .disabled(appState.updateState == .checking)
                }
                if case .available(let release) = appState.updateState {
                    availableUpdate(release)
                }
            }

            Section {
                link(.linkProject, symbolName: "chevron.left.forwardslash.chevron.right", url: appState.updateChecker.repositoryURL)
                link(.btnViewReleaseNotes, symbolName: "doc.text", url: appState.releasesPageURL)
                link(.linkFeedback, symbolName: "bubble.left.and.bubble.right", url: appState.updateChecker.issuesURL)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var updateStatus: some View {
        switch appState.updateState {
        case .idle:
            Text("\(appState.t(.labelCurrentVersion)) v\(appState.currentVersionString)")
        case .checking:
            ProgressView()
                .controlSize(.small)
            Text(appState.t(.updateChecking))
                .foregroundStyle(.secondary)
        case .upToDate(let current):
            Label(appState.tf(.updateUpToDateFormat, current), systemImage: "checkmark.circle.fill")
                .symbolRenderingMode(.multicolor)
        case .available(let release):
            Label(appState.tf(.updateAvailableFormat, release.version.description), systemImage: "arrow.down.circle.fill")
                .foregroundStyle(Color.accentColor)
                .fontWeight(.semibold)
        case .error(let message):
            Label(appState.tf(.updateFailedFormat, message), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .lineLimit(2)
        }
    }

    private func availableUpdate(_ release: ReleaseInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                UpdateButtons(release: release, appState: appState, installer: appState.updateInstaller, onDownload: {})
                Button(appState.t(.btnViewUpdate)) { appState.openUpdateWindow() }
                Button(appState.t(appState.copiedBrewCommand ? .btnCopied : .btnCopyBrewUpgrade)) {
                    appState.copyBrewUpgradeCommand()
                }
            }
            UpdateProgressRow(appState: appState, installer: appState.updateInstaller)
        }
    }

    private func link(_ title: L10nKey, symbolName: String, url: URL) -> some View {
        Button {
            appState.openURL(url)
        } label: {
            HStack {
                Image(systemName: symbolName)
                    .foregroundStyle(.secondary)
                    .frame(width: 26)
                Text(appState.t(title))
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
