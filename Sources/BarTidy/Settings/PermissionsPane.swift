import SwiftUI
import BarTidyCore

/// 权限与日志页：各项授权的状态，以及自愈的记录。
struct PermissionsPane: View {
    private static let timeFormat = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)

    @ObservedObject var appState: AppState

    var body: some View {
        Form {
            Section {
                PermissionRow(
                    appState: appState, symbolName: "hand.raised.fill",
                    title: appState.t(.permAccessibilityTitle), detail: appState.t(.permAccessibilityDetail),
                    buttonTitle: appState.t(.btnOpenSystemSettings), isGranted: appState.permissions.accessibilityGranted
                ) {
                    PermissionManager.requestAccessibility()
                    PermissionManager.openAccessibilitySettings()
                }
                if PermissionManager.needsLayoutAccess {
                    PermissionRow(
                        appState: appState, symbolName: "menubar.rectangle",
                        title: appState.t(.permLayoutTitle), detail: appState.t(.permLayoutDetail),
                        buttonTitle: appState.t(.btnAllowAccess), isGranted: appState.permissions.layoutAccessGranted
                    ) {
                        Task { await appState.requestLayoutAccess() }
                    }
                }
                PermissionRow(
                    appState: appState, symbolName: "camera.viewfinder",
                    title: appState.t(.permScreenRecordingTitle), detail: appState.t(.permScreenRecordingDetail),
                    buttonTitle: appState.t(.btnOpenSystemSettings), isGranted: appState.permissions.screenRecordingGranted
                ) {
                    PermissionManager.requestScreenRecording()
                    PermissionManager.openScreenRecordingSettings()
                }
            }

            Section(appState.t(.logsHeading)) {
                ForEach(appState.diagnosticLogs, content: logRow)
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.refreshPermissions()
                } label: {
                    Label(appState.t(.btnRefreshPermissions), systemImage: "arrow.clockwise")
                }
                .help(appState.t(.btnRefreshPermissions))
            }
        }
        .onAppear { appState.refreshPermissions() }
    }

    private func logRow(_ entry: DiagnosticEvent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(color(of: entry.level))
                .frame(width: 6, height: 6)
                .accessibilityLabel(entry.level.rawValue)
            Text(entry.timestamp, format: Self.timeFormat)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(entry.message)
                .font(.callout)
                .textSelection(.enabled)
        }
    }

    private func color(of level: DiagnosticEvent.Level) -> Color {
        switch level {
        case .info: return .secondary.opacity(0.5)
        case .healed: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}

private struct PermissionRow: View {
    let appState: AppState
    let symbolName: String
    let title: String
    let detail: String
    let buttonTitle: String
    let isGranted: Bool
    let onRequest: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if isGranted {
                Label(appState.t(.permGranted), systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
            } else {
                Button(buttonTitle, action: onRequest)
            }
        }
        .padding(.vertical, 3)
    }
}
