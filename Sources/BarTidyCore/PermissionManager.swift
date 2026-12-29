import Foundation
import AppKit
import ApplicationServices
import CoreGraphics

/// Centralized TCC permission checker and system-settings deep-linker.
public enum PermissionManager {
    public struct Status: Equatable, Sendable {
        public let accessibilityGranted: Bool
        public let screenRecordingGranted: Bool

        public init(accessibilityGranted: Bool, screenRecordingGranted: Bool) {
            self.accessibilityGranted = accessibilityGranted
            self.screenRecordingGranted = screenRecordingGranted
        }

        /// Whether to show the permission guide. Screen Recording is optional: it only counts while it would be used
        /// and until the user has gone on without it.
        public func needsGuide(preferences: BarTidyPreferences) -> Bool {
            if !accessibilityGranted { return true }
            return !screenRecordingGranted && preferences.iconStyle == .captured && !preferences.skipsScreenRecording
        }
    }

    /// macOS 27.3 renamed "Accessibility" to "System & App Protection Override" and changed how apps are added there.
    public static var isAccessibilityRenamed: Bool {
        ProtectionIndicator.isSupported
    }

    public static func currentStatus() -> Status {
        Status(
            accessibilityGranted: AXIsProcessTrusted(),
            screenRecordingGranted: CGPreflightScreenCaptureAccess()
        )
    }

    /// Prompts macOS Accessibility permission sheet if not already trusted.
    @discardableResult
    public static func requestAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Prompts macOS Screen Recording permission dialog if not already granted.
    @discardableResult
    public static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
