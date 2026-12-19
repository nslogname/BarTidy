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

    /// Spacing below this makes glyphs touch, so previews cropped from the menu bar pick up neighbor edges.
    public var isCramped: Bool {
        (spacing ?? MenuBarSpacing.systemDefault) < MenuBarSpacing.crampedThreshold
            || (selectionPadding ?? MenuBarSpacing.systemDefault) < MenuBarSpacing.crampedThreshold
    }
}

/// Spacing choices offered in Settings; both keys get the same value, like other menu bar managers do.
public enum MenuBarSpacingPreset: String, CaseIterable, Identifiable, Sendable {
    case system
    case comfortable
    case compact
    case tight

    public var id: String { rawValue }

    /// Value written to both keys; nil removes them so macOS uses its default.
    public var value: Int? {
        switch self {
        case .system: return nil
        case .comfortable: return 12
        case .compact: return 8
        case .tight: return 4
        }
    }

    public func localizedTitle(lang: AppLanguage) -> String {
        switch self {
        case .system: return L10n.text(.spacingPresetSystem, lang: lang)
        case .comfortable: return L10n.text(.spacingPresetComfortable, lang: lang)
        case .compact: return L10n.text(.spacingPresetCompact, lang: lang)
        case .tight: return L10n.text(.spacingPresetTight, lang: lang)
        }
    }

    /// The preset that produced `overrides`, or nil for values written by something else.
    public static func matching(_ overrides: MenuBarSpacingOverrides) -> MenuBarSpacingPreset? {
        guard overrides.isCustomized else {
            return .system
        }
        guard overrides.spacing == overrides.selectionPadding else {
            return nil
        }
        return allCases.first { $0.value != nil && $0.value == overrides.spacing }
    }
}

/// Reads and writes the current-host `NSStatusItemSpacing` / `NSStatusItemSelectionPadding` overrides
/// (`defaults -currentHost write -globalDomain ...`). Every app reads them when it launches, so a change
/// only shows once the apps owning status items relaunch (or after logging out and back in).
public enum MenuBarSpacing {
    public static let spacingKey = "NSStatusItemSpacing"
    public static let selectionPaddingKey = "NSStatusItemSelectionPadding"

    /// macOS default for both keys.
    public static let systemDefault = 16

    public static let crampedThreshold = 8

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

    /// Writes a preset to both keys, or removes them for `.system`.
    /// - Parameters:
    ///   - preset: Spacing to use.
    ///   - applicationID: Injectable so tests can use a throwaway domain.
    /// - Returns: True when reading back shows the preset.
    @discardableResult
    public static func apply(_ preset: MenuBarSpacingPreset, applicationID: CFString = kCFPreferencesAnyApplication) -> Bool {
        guard let value = preset.value else {
            return restoreSystemDefaults(applicationID: applicationID)
        }
        for key in [spacingKey, selectionPaddingKey] {
            CFPreferencesSetValue(key as CFString, value as CFNumber, applicationID, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        }
        _ = CFPreferencesSynchronize(applicationID, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return MenuBarSpacingPreset.matching(currentOverrides(applicationID: applicationID)) == preset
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
