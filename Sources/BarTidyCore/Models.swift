import Foundation
import CoreGraphics

/// The three canonical zones managed by BarTidy on the macOS menu bar.
/// Right-to-left visual layout: [Always Hidden] | alwaysHiddenSpacer | [Hidden] | hiddenSpacer | [Shown] | [Toggle]
public enum MenuBarSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case shown
    case hidden
    case alwaysHidden

    public var id: String { rawValue }

    public func localizedTitle(lang: AppLanguage) -> String {
        switch self {
        case .shown: return L10n.text(.sectionShownTitle, lang: lang)
        case .hidden: return L10n.text(.sectionHiddenTitle, lang: lang)
        case .alwaysHidden: return L10n.text(.sectionAlwaysHiddenTitle, lang: lang)
        }
    }

    public func localizedSubtitle(lang: AppLanguage) -> String {
        switch self {
        case .shown: return L10n.text(.sectionShownSubtitle, lang: lang)
        case .hidden: return L10n.text(.sectionHiddenSubtitle, lang: lang)
        case .alwaysHidden: return L10n.text(.sectionAlwaysHiddenSubtitle, lang: lang)
        }
    }

    public var displayTitle: String { localizedTitle(lang: .system) }
    public var subtitle: String { localizedSubtitle(lang: .system) }
}

/// How hidden items are revealed when the user expands BarTidy.
/// How status items are drawn in the Layout Manager and Popup Bar.
public enum MenuBarIconStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Live captures of the menu bar glyphs (needs Screen Recording).
    case captured
    /// Each item's app icon, for a uniform look when captures are unavailable or crowded.
    case appIcon

    public var id: String { rawValue }

    public func localizedTitle(lang: AppLanguage) -> String {
        switch self {
        case .captured: return L10n.text(.iconStyleCaptured, lang: lang)
        case .appIcon: return L10n.text(.iconStyleAppIcon, lang: lang)
        }
    }
}

public enum ExpandPresentationMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case inline
    case popupBar

    public var id: String { rawValue }

    public func localizedTitle(lang: AppLanguage) -> String {
        switch self {
        case .inline: return L10n.text(.expandInline, lang: lang)
        case .popupBar: return L10n.text(.expandPopupBar, lang: lang)
        }
    }

    public var displayTitle: String { localizedTitle(lang: .system) }
}

/// Stable cross-restart identity for a menu bar status item.
/// Never relies on ephemeral CGWindowID or PID as the primary persistence key.
public struct MenuBarItemIdentity: Hashable, Codable, Sendable {
    /// Bundle ID when available, otherwise normalized owner process name.
    public let ownerKey: String
    /// Stable 0-based index among multiple status items owned by the same app (ordered right-to-left when visible).
    public let itemIndex: Int
    /// Optional window/AX title if non-empty and not generic ("Item-0", "Menu Item").
    public let hintTitle: String?

    public init(ownerKey: String, itemIndex: Int = 0, hintTitle: String? = nil) {
        self.ownerKey = ownerKey
        self.itemIndex = itemIndex
        if let hint = hintTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !hint.isEmpty,
           hint != "Menu Item",
           !hint.hasPrefix("Item-") {
            self.hintTitle = hint
        } else {
            self.hintTitle = nil
        }
    }

    public var isProcessScoped: Bool { hintTitle?.hasPrefix("instance:") == true }

    /// Canonical string key stored in preferences JSON.
    public var persistenceKey: String {
        if let hintTitle {
            return "\(ownerKey)#\(hintTitle)"
        }
        return "\(ownerKey)#\(itemIndex)"
    }
}

/// Point-in-time snapshot of a discovered menu bar status item window.
public struct MenuBarItemSnapshot: Identifiable, Hashable, Sendable {
    public var id: String { identity.persistenceKey }

    public let windowID: CGWindowID
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let ownerName: String
    public let windowTitle: String
    public let identity: MenuBarItemIdentity
    /// Right-to-left slot within this PID, independent of the owner-wide persistence index.
    public let processItemIndex: Int
    /// Window frame in global CoreGraphics coordinates (origin at top-left of main display).
    public let frame: CGRect
    /// True when the item has been pushed off the visible screen bounds (e.g. by a collapsed spacer).
    public let isOffscreen: Bool
    /// True for macOS system items that cannot be Cmd+Dragged (Clock, Control Center, Siri).
    public let isSystemImmovable: Bool
    /// Current inferred section based on spacer geometry.
    public let currentSection: MenuBarSection

    /// Optional friendly display override (e.g. "Wi-Fi", "声音", "QQ #2").
    public private(set) var customDisplayName: String?

    /// Cold scans can mix live entries with folded placeholders. Number only after merging both.
    public static func distinguishingOwners(_ items: [Self]) -> [Self] {
        var result = items
        let groups = Dictionary(grouping: items.indices.filter { !items[$0].isSystemImmovable }) {
            items[$0].ownerName
        }
        for (name, indices) in groups where indices.count > 1 {
            let sorted = indices.sorted { items[$0].id < items[$1].id }
            for (offset, index) in sorted.enumerated() {
                result[index].customDisplayName = "\(name) #\(offset + 1)"
            }
        }
        return result
    }
    /// Optional SF Symbol fallback when Screen Recording permission is not granted (e.g. Control Center items).
    public let fallbackSymbolName: String?
    /// macOS 27+: the item's key in MenuBarAgent's `TrailingItemPreferredPositions`, used to move it.
    public let menuBarAgentKey: String?

    public init(
        windowID: CGWindowID,
        pid: pid_t,
        bundleIdentifier: String?,
        ownerName: String,
        windowTitle: String,
        identity: MenuBarItemIdentity,
        frame: CGRect,
        isOffscreen: Bool,
        isSystemImmovable: Bool,
        currentSection: MenuBarSection,
        customDisplayName: String? = nil,
        fallbackSymbolName: String? = nil,
        processItemIndex: Int? = nil,
        menuBarAgentKey: String? = nil
    ) {
        self.windowID = windowID
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.ownerName = ownerName
        self.windowTitle = windowTitle
        self.identity = identity
        self.processItemIndex = processItemIndex ?? identity.itemIndex
        self.frame = frame
        self.isOffscreen = isOffscreen
        self.isSystemImmovable = isSystemImmovable
        self.currentSection = currentSection
        self.customDisplayName = customDisplayName
        self.fallbackSymbolName = fallbackSymbolName
        self.menuBarAgentKey = menuBarAgentKey
    }

    public var displayName: String {
        if let customDisplayName, !customDisplayName.isEmpty {
            return customDisplayName
        }
        if !windowTitle.isEmpty,
           windowTitle != "Item-0",
           windowTitle != "Menu Item",
           windowTitle != ownerName,
           Double(windowTitle) == nil {
            return "\(ownerName) (\(windowTitle))"
        }
        return ownerName
    }
}

/// Geometry of BarTidy's own sentinel NSStatusItems on the active display.
public struct SpacerGeometry: Equatable, Sendable {
    public let screenBounds: CGRect
    public let toggleFrame: CGRect?
    public let hiddenSpacerFrame: CGRect?
    public let alwaysHiddenSpacerFrame: CGRect?
    public let isHiddenExpanded: Bool
    public let isAlwaysHiddenExpanded: Bool

    public init(
        screenBounds: CGRect,
        toggleFrame: CGRect?,
        hiddenSpacerFrame: CGRect?,
        alwaysHiddenSpacerFrame: CGRect?,
        isHiddenExpanded: Bool,
        isAlwaysHiddenExpanded: Bool
    ) {
        self.screenBounds = screenBounds
        self.toggleFrame = toggleFrame
        self.hiddenSpacerFrame = hiddenSpacerFrame
        self.alwaysHiddenSpacerFrame = alwaysHiddenSpacerFrame
        self.isHiddenExpanded = isHiddenExpanded
        self.isAlwaysHiddenExpanded = isAlwaysHiddenExpanded
    }
}

/// User configuration persisted in Application Support/BarTidy/preferences.json.
public struct BarTidyPreferences: Codable, Equatable, Sendable {
    public var version: Int = 1
    /// UI display language (`system`, `zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`).
    public var language: AppLanguage = .system
    /// Maps MenuBarItemIdentity.persistenceKey -> desired MenuBarSection.
    public var itemRules: [String: MenuBarSection] = [:]
    /// Desired left-to-right order of persistenceKeys within each section.
    public var sectionOrder: [String: [String]] = [:]
    /// Default destination for newly discovered apps not yet in itemRules.
    public var defaultSectionForNewItems: MenuBarSection = .shown
    /// Reveal style when expanding hidden items (inline is instant & rock-solid by default).
    public var expandMode: ExpandPresentationMode = .inline
    /// Draw items with captured menu bar glyphs (default) or always with their app icons.
    public var iconStyle: MenuBarIconStyle = .captured
    /// Enable the 3rd "Always Hidden" zone with its own sentinel spacer.
    public var alwaysHiddenEnabled: Bool = true
    /// Automatically expand when hovering over the BarTidy toggle icon.
    public var hoverToExpand: Bool = false
    /// Automatically re-collapse after N seconds of inactivity (0 disables auto-collapse).
    public var autoCollapseSeconds: Double = 8.0
    /// Automatically detect and rescue newly relaunched apps trapped behind a collapsed spacer.
    public var autoHealOnAppLaunch: Bool = true
    /// Automatically re-collapse Popup Bar after forwarding a click to a hidden item.
    public var collapseAfterPopupClick: Bool = true
    /// Automatically check GitHub Releases for newer versions on startup (non-intrusive).
    public var autoCheckForUpdates: Bool = true
    /// Persistence keys of menu bar items whose glyph changes should be watched.
    public var watchedItemKeys: [String] = []
    /// Timed show versus always-show while the watched icon stays different from its baseline.
    public var iconWatchShowMode: IconWatchShowMode = .timed
    /// Timed reveal length in seconds. Clamped to tens of seconds through tens of minutes.
    public var iconWatchDurationSeconds: Double = IconWatchDuration.defaultSeconds

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        self.itemRules = try c.decodeIfPresent([String: MenuBarSection].self, forKey: .itemRules) ?? [:]
        self.sectionOrder = try c.decodeIfPresent([String: [String]].self, forKey: .sectionOrder) ?? [:]
        self.defaultSectionForNewItems = try c.decodeIfPresent(MenuBarSection.self, forKey: .defaultSectionForNewItems) ?? .shown
        self.expandMode = try c.decodeIfPresent(ExpandPresentationMode.self, forKey: .expandMode) ?? .inline
        self.iconStyle = try c.decodeIfPresent(MenuBarIconStyle.self, forKey: .iconStyle) ?? .captured
        self.alwaysHiddenEnabled = try c.decodeIfPresent(Bool.self, forKey: .alwaysHiddenEnabled) ?? true
        self.hoverToExpand = try c.decodeIfPresent(Bool.self, forKey: .hoverToExpand) ?? false
        self.autoCollapseSeconds = try c.decodeIfPresent(Double.self, forKey: .autoCollapseSeconds) ?? 8.0
        self.autoHealOnAppLaunch = try c.decodeIfPresent(Bool.self, forKey: .autoHealOnAppLaunch) ?? true
        self.collapseAfterPopupClick = try c.decodeIfPresent(Bool.self, forKey: .collapseAfterPopupClick) ?? true
        self.autoCheckForUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckForUpdates) ?? true
        self.watchedItemKeys = try c.decodeIfPresent([String].self, forKey: .watchedItemKeys) ?? []
        self.iconWatchShowMode = try c.decodeIfPresent(IconWatchShowMode.self, forKey: .iconWatchShowMode) ?? .timed
        let storedDuration = try c.decodeIfPresent(Double.self, forKey: .iconWatchDurationSeconds) ?? IconWatchDuration.defaultSeconds
        self.iconWatchDurationSeconds = IconWatchDuration.clamp(storedDuration)
    }

    public func desiredSection(for identity: MenuBarItemIdentity) -> MenuBarSection {
        explicitRule(for: identity) ?? defaultSectionForNewItems
    }

    /// The user's saved rule for `identity`, or nil when the item has never been assigned a section.
    public func explicitRule(for identity: MenuBarItemIdentity) -> MenuBarSection? {
        if let exact = itemRules[identity.persistenceKey] {
            return exact
        }
        // Fallback: match by ownerKey#index if hintTitle changed between app versions.
        guard !identity.isProcessScoped else { return nil }
        return itemRules["\(identity.ownerKey)#\(identity.itemIndex)"]
    }
}

/// Structured diagnostic log entry for self-healing and move operations.
public struct DiagnosticEvent: Identifiable, Sendable {
    public enum Level: String, Sendable {
        case info
        case healed
        case warning
        case error
    }

    public let id: UUID
    public let timestamp: Date
    public let level: Level
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), level: Level, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}
