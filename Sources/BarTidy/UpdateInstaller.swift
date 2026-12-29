import Foundation
import Combine
import os
import Sparkle
import BarTidyCore

/// Downloads, verifies and installs a release through Sparkle, then relaunches BarTidy.
/// `UpdateChecker` decides which release that is; every release carries an appcast describing only itself.
@MainActor
public final class UpdateInstaller: NSObject, ObservableObject {
    public enum Phase: Equatable {
        case idle
        case preparing
        /// Fraction downloaded, or nil while the size is unknown.
        case downloading(Double?)
        case extracting
        case installing
        case failed

        public var isActive: Bool {
            switch self {
            case .idle, .failed: return false
            case .preparing, .downloading, .extracting, .installing: return true
            }
        }
    }

    @Published public private(set) var phase: Phase = .idle

    private static let logger = Logger(subsystem: "BarTidy", category: "UpdateInstaller")

    private var updater: SPUUpdater?
    private var appcastURL: URL?
    private var cancellation: (() -> Void)?
    private var expectedBytes: UInt64 = 0
    private var receivedBytes: UInt64 = 0

    /// Whether the running step can still be called off.
    public var canCancel: Bool { cancellation != nil }

    /// Starts installing without further questions: the user already chose to update in BarTidy's own window.
    public func install(_ release: ReleaseInfo) {
        guard !phase.isActive, let url = release.appcastURL else { return }
        appcastURL = url
        phase = .preparing
        do {
            let updater = try self.updater ?? makeUpdater()
            self.updater = updater
            updater.checkForUpdates()
        } catch {
            fail(error)
        }
    }

    public func cancel() {
        let cancel = cancellation
        cancellation = nil
        cancel?()
    }

    private func makeUpdater() throws -> SPUUpdater {
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        try updater.start()
        return updater
    }

    /// Sparkle words its errors in the system language, not in the one chosen in BarTidy, so they only go to the log.
    private func fail(_ error: Error) {
        Self.logger.error("Update failed: \(error as NSError, privacy: .public)")
        cancellation = nil
        phase = .failed
    }
}

extension UpdateInstaller: SPUUpdaterDelegate {
    public func feedURLString(for updater: SPUUpdater) -> String? {
        appcastURL?.absoluteString
    }
}

extension UpdateInstaller: SPUUserDriver {
    public func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        // BarTidy checks by itself, see `UpdateChecker`.
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }

    public func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        self.cancellation = cancellation
        phase = .preparing
    }

    public func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        cancellation = nil
        reply(.install)
    }

    public func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}

    public func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    public func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        fail(error)
        acknowledgement()
    }

    public func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        fail(error)
        acknowledgement()
    }

    public func showDownloadInitiated(cancellation: @escaping () -> Void) {
        self.cancellation = cancellation
        expectedBytes = 0
        receivedBytes = 0
        phase = .downloading(nil)
    }

    public func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expectedBytes = expectedContentLength
    }

    public func showDownloadDidReceiveData(ofLength length: UInt64) {
        receivedBytes += length
        phase = .downloading(expectedBytes > 0 ? min(1, Double(receivedBytes) / Double(expectedBytes)) : nil)
    }

    public func showDownloadDidStartExtractingUpdate() {
        cancellation = nil
        phase = .extracting
    }

    public func showExtractionReceivedProgress(_ progress: Double) {}

    public func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        phase = .installing
        reply(.install)
    }

    public func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        phase = .installing
    }

    public func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    public func dismissUpdateInstallation() {
        cancellation = nil
        // A failure stays on screen until the next attempt.
        if phase.isActive {
            phase = .idle
        }
    }
}
