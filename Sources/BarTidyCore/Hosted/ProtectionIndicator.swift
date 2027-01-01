import AppKit

/// How the "System & App Protection Override" indicator appears in the menu bar.
public enum ProtectionIndicatorStyle: String, CaseIterable, Identifiable, Sendable {
    case hidden
    case pill
    case icon

    public var id: String { rawValue }

    public func localizedTitle(lang: AppLanguage) -> String {
        switch self {
        case .hidden: return L10n.text(.protectionIndicatorHidden, lang: lang)
        case .pill: return L10n.text(.protectionIndicatorPill, lang: lang)
        case .icon: return L10n.text(.protectionIndicatorIcon, lang: lang)
        }
    }
}

/// macOS 27.3+: controls the "System & App Protection Override" indicator that macOS keeps in the menu bar while an app
/// uses Accessibility access. It is a Live Activity pill, or an icon when that Live Activity is turned off. MenuBarAgent
/// never folds either of them, so they cannot simply go to a hidden zone.
///
/// Removing the icon: Control Center keeps a list of apps allowed in the menu bar. MenuBarAgent ignores "not allowed" for an icon it creates
/// after that, for example after a restart, but removes the icon when the entry changes from allowed to not allowed.
/// The approach comes from Disbar (https://github.com/stuible/disbar, MIT License).
public enum ProtectionIndicator {
    public static let bundleID = "com.apple.accessibility.AXVisualSupportAgent"

    /// Folder the user has to give BarTidy access to when macOS refuses it.
    public static var settingsFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences", isDirectory: true)
    }

    private static let listKey = "trackedApplications"

    private static let allowedKey = "isAllowed"

    /// Time MenuBarAgent gets to notice "allowed" before it is taken back (it reacted within 0.07s in tests).
    private static let flipDelay: TimeInterval = 0.2

    private static let liveActivitiesDomain = "com.apple.liveactivitiesd" as CFString

    /// Whether each app may show Live Activities, by bundle ID.
    private static let liveActivityRecordsKey = "AppAuthorizationRecords" as CFString

    private static let accessibilityDomain = "com.apple.universalaccess" as CFString

    /// Apps whose Accessibility use does not bring up the pill.
    private static let hiddenClientsKey = "APIUsageLiveActivityHiddenClients" as CFString

    private static var domain: CFString {
        settingsFolder.appendingPathComponent("group.com.apple.controlcenter").path as CFString
    }

    public static var isSupported: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
    }

    /// Style the menu bar has now. The pill follows macOS's own setting, so a change in System Settings shows up here too.
    public static func style(hidesIcon: Bool, isPillAllowed: Bool) -> ProtectionIndicatorStyle {
        if isPillAllowed { return .pill }
        return hidesIcon ? .hidden : .icon
    }

    /// macOS allows the pill until it is turned off.
    public static func isPillAllowed() -> Bool {
        liveActivityRecords()[bundleID] as? Bool ?? true
    }

    /// Turns the indicator's Live Activity on or off; macOS shows the icon while it is off.
    /// - Returns: False when the setting was not saved.
    public static func setPillAllowed(_ isAllowed: Bool) -> Bool {
        let records = liveActivityRecords().merging([bundleID: isAllowed]) { _, new in new }
        guard save(records as CFDictionary, key: liveActivityRecordsKey, domain: liveActivitiesDomain) else { return false }
        // Turning it off takes effect at once.
        guard isAllowed else { return true }
        // Apps left on this list, for example by Disbar, would keep the pill away.
        let isListCleared = save(nil, key: hiddenClientsKey, domain: accessibilityDomain)
        // The agent asks for its pill only when it starts; launchd starts it again right away.
        for agent in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            kill(agent.processIdentifier, SIGTERM)
        }
        return isListCleared
    }

    /// Whether BarTidy may change the list, checked by saving it unchanged. The first call may bring up macOS's prompt
    /// about data from other apps.
    public static func canEditList() -> Bool {
        readList().map(writeList) ?? false
    }

    /// Removes the icon that is on screen now. Blocks for a moment; call it off the main actor.
    /// - Returns: False when the list could not be changed.
    public static func removeIcon() -> Bool {
        guard setAllowed(true) else { return false }
        Thread.sleep(forTimeInterval: flipDelay)
        return setAllowed(false)
    }

    /// Lets macOS show the icon again. An icon without an entry was never removed, so there is nothing to report then.
    public static func restoreIcon() {
        _ = setAllowed(true)
    }

    /// Changes only the icon's own entry; every other app's entry is kept as it is.
    /// - Parameters:
    ///   - list: Control Center's list, alternating between a key and its settings.
    ///   - isAllowed: New value.
    /// - Returns: The new list, or nil when the format is unknown or the icon has no entry.
    public static func list(_ list: [Any], settingAllowed isAllowed: Bool) -> [Any]? {
        guard list.count.isMultiple(of: 2) else { return nil }
        let indices = stride(from: 0, to: list.count, by: 2).filter { owner(ofKey: list[$0]) == bundleID }
        guard !indices.isEmpty else { return nil }
        var updated = list
        for index in indices {
            guard var settings = list[index + 1] as? [String: Any], settings[allowedKey] is Bool else { return nil }
            settings[allowedKey] = isAllowed
            updated[index + 1] = settings
        }
        return updated
    }

    /// Reads the bundle ID from a key such as `["bundle": ["_0": "com.example.app"]]`.
    private static func owner(ofKey key: Any) -> String? {
        ((key as? [String: Any])?["bundle"] as? [String: Any])?["_0"] as? String
    }

    private static func setAllowed(_ isAllowed: Bool) -> Bool {
        readList().flatMap { list($0, settingAllowed: isAllowed) }.map(writeList) ?? false
    }

    private static func writeList(_ list: [Any]) -> Bool {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0) else {
            return false
        }
        return save(data as CFData, key: listKey as CFString, domain: domain)
    }

    private static func save(_ value: CFPropertyList?, key: CFString, domain: CFString) -> Bool {
        CFPreferencesSetValue(key, value, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private static func liveActivityRecords() -> [String: Any] {
        CFPreferencesSynchronize(liveActivitiesDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue(
            liveActivityRecordsKey, liveActivitiesDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        ) as? [String: Any] ?? [:]
    }

    private static func readList() -> [Any]? {
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              let data = CFPreferencesCopyValue(
                  listKey as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
              ) as? Data else {
            return nil
        }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [Any]
    }
}
