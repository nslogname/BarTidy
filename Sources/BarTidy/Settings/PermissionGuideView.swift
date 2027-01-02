import SwiftUI
import BarTidyCore

/// Takes the place of the settings tabs while a permission is missing, and follows the grants live.
struct PermissionGuideView: View {
    private static let pollInterval: UInt64 = 1_000_000_000

    @ObservedObject var appState: AppState

    var body: some View {
        let status = appState.permissions
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text(appState.t(.permGuideTitle))
                    .font(.title2.bold())
                Text(appState.t(.permGuideSubtitle))
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            VStack(spacing: 12) {
                PermissionGuideRow(
                    appState: appState,
                    systemImage: "hand.raised.fill",
                    title: PermissionManager.isAccessibilityRenamed
                        ? appState.t(.permGuideOverrideTitle) : appState.t(.permAccessibilityTitle),
                    badge: appState.t(.permGuideRequired),
                    detail: appState.t(.permAccessibilityDetail),
                    steps: PermissionManager.isAccessibilityRenamed
                        ? appState.t(.permGuideOverrideSteps) : appState.t(.permGuideAccessibilitySteps),
                    isGranted: status.accessibilityGranted,
                    onRequest: {
                        PermissionManager.requestAccessibility()
                        PermissionManager.openAccessibilitySettings()
                    }
                )
                if PermissionManager.needsLayoutAccess {
                    PermissionGuideRow(
                        appState: appState,
                        systemImage: "menubar.rectangle",
                        title: appState.t(.permLayoutTitle),
                        badge: appState.t(.permGuideRequired),
                        detail: appState.t(.permLayoutDetail),
                        steps: appState.t(.permLayoutSteps),
                        buttonTitle: appState.t(.btnAllowAccess),
                        isGranted: status.layoutAccessGranted,
                        onRequest: { Task { await appState.requestLayoutAccess() } }
                    )
                }
                PermissionGuideRow(
                    appState: appState,
                    systemImage: "camera.viewfinder",
                    title: appState.t(.permScreenRecordingTitle),
                    badge: appState.t(.permGuideOptional),
                    detail: appState.t(.permScreenRecordingDetail),
                    steps: appState.t(.permGuideScreenRecordingSteps),
                    isGranted: status.screenRecordingGranted,
                    onRequest: {
                        PermissionManager.requestScreenRecording()
                        PermissionManager.openScreenRecordingSettings()
                    }
                )
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                if !status.canArrangeIcons {
                    ProgressView()
                        .controlSize(.small)
                    Text(appState.t(.permGuideWaiting))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !status.canArrangeIcons {
                    Button(appState.t(.permGuideLater)) { appState.closePermissionGuide() }
                }
                Button(appState.t(.permGuideContinue)) { appState.closePermissionGuide() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!status.canArrangeIcons)
            }
        }
        .frame(maxWidth: 560)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            while !Task.isCancelled {
                await appState.followPermissionGrants()
                try? await Task.sleep(nanoseconds: Self.pollInterval)
            }
        }
    }
}

/// One permission: what it is for, how to turn it on, and whether it is on.
private struct PermissionGuideRow: View {
    @ObservedObject var appState: AppState
    let systemImage: String
    let title: String
    let badge: String
    let detail: String
    let steps: String
    var buttonTitle: String?
    let isGranted: Bool
    let onRequest: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.headline)
                    Text(badge)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                }
                Text(detail)
                    .foregroundStyle(.secondary)
                if !isGranted {
                    Text(steps)
                        .lineSpacing(3)
                        .padding(.top, 3)
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if isGranted {
                Label(appState.t(.permGranted), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button(buttonTitle ?? appState.t(.btnOpenSystemSettings), action: onRequest)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.quinary)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
        )
    }
}
