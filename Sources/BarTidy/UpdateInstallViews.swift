import SwiftUI
import BarTidyCore

/// Progress or failure of a running update. Empty while nothing is happening.
struct UpdateProgressRow: View {
    @ObservedObject var appState: AppState
    @ObservedObject var installer: UpdateInstaller

    var body: some View {
        if installer.phase == .failed {
            Label(appState.t(.updateInstallFailed), systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        } else if let title {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                }
                if installer.canCancel {
                    Button(appState.t(.btnCancel)) { installer.cancel() }
                        .controlSize(.small)
                }
            }
        }
    }

    private var title: String? {
        switch installer.phase {
        case .idle, .failed: return nil
        case .preparing: return appState.t(.updatePhasePreparing)
        case .downloading: return appState.t(.updatePhaseDownloading)
        case .extracting: return appState.t(.updatePhaseExtracting)
        case .installing: return appState.t(.updatePhaseInstalling)
        }
    }

    private var fraction: Double? {
        if case .downloading(let fraction) = installer.phase { return fraction }
        return nil
    }
}

/// Installs the release in place. Offers the DMG instead when the release has no appcast, and next to it after a failure.
struct UpdateButtons: View {
    let release: ReleaseInfo
    @ObservedObject var appState: AppState
    @ObservedObject var installer: UpdateInstaller
    let onDownload: () -> Void

    var body: some View {
        if let dmgURL = release.dmgDownloadURL, release.appcastURL == nil || installer.phase == .failed {
            Button(appState.t(.btnDownloadDMG)) {
                appState.openURL(dmgURL)
                onDownload()
            }
        }
        if release.appcastURL != nil {
            Button(appState.t(.btnUpdateNow)) {
                installer.install(release)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(installer.phase.isActive)
        }
    }
}
