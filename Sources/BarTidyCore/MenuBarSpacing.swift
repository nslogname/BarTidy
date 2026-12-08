import Foundation

/// Current-host overrides of the macOS menu bar status item spacing preferences (nil = macOS default).
public struct MenuBarSpacingOverrides: Equatable, Sendable {
    public let spacing: Int?
    public let selectionPadding: Int?

    public init(spacing: Int?, selectionPadding: Int?) {
        self.spacing = spacing
        self.selectionPadding = selectionPadding
    }

    public var isCustomized: Bool { spacing != nil || selectionPadding != nil }
}

/// Detects and clears `NSStatusItemSpacing` / `NSStatusItemSelectionPadding` overrides
/// (`defaults -currentHost write -globalDomain ...`), typically left behind by other menu bar tools.
/// BarTidy never writes custom values; it only offers to restore the macOS defaults.
public enum MenuBarSpacing {
    public static let spacingKey = "NSStatusItemSpacing"
    public static let selectionPaddingKey = "NSStatusItemSelectionPadding"

    /// Reads the overrides. `applicationID` is injectable so tests can use a throwaway domain.
    public static func currentOverrides(applicationID: CFString = kCFPreferencesAnyApplication) -> MenuBarSpacingOverrides {
        _ = CFPreferencesSynchronize(applicationID, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return MenuBarSpacingOverrides(
            spacing: intValue(forKey: spacingKey, applicationID: applicationID),
            selectionPadding: intValue(forKey: selectionPaddingKey, applicationID: applicationID)
        )
    }

    /// Deletes both overrides so macOS falls back to its default spacing (fully applies after logging out and back in).
    /// Returns true when no override remains afterwards.
    @discardableResult
    public static func restoreSystemDefaults(applicationID: CFString = kCFPreferencesAnyApplication) -> Bool {
        for key in [spacingKey, selectionPaddingKey] {
            CFPreferencesSetValue(key as CFString, nil, applicationID, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        }
        _ = CFPreferencesSynchronize(applicationID, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return !currentOverrides(applicationID: applicationID).isCustomized
    }

    /// `defaults write -int` stores a number, `defaults write` without a type stores a string; accept both.
    private static func intValue(forKey key: String, applicationID: CFString) -> Int? {
        let raw = CFPreferencesCopyValue(key as CFString, applicationID, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        if let number = raw as? NSNumber {
            return number.intValue
        }
        if let string = raw as? String {
            return Int(string.trimmingCharacters(in: .whitespaces))
        }
        return nil
    }
}
