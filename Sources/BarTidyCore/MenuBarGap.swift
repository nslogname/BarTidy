import Foundation

/// macOS 27+: a gap the user puts between two icons, optionally with a mark in it. BarTidy shows it as a status item of
/// its own, so the Layout Manager, ⌘-drags and MenuBarAgent's saved positions treat it like any other icon.
public struct MenuBarGap: Codable, Equatable, Identifiable, Sendable {
    public enum Mark: String, Codable, CaseIterable, Identifiable, Sendable {
        case none
        case line
        case dot
        case symbol

        public var id: String { rawValue }

        public func localizedTitle(lang: AppLanguage) -> String {
            switch self {
            case .none: return L10n.text(.gapMarkNone, lang: lang)
            case .line: return L10n.text(.gapMarkLine, lang: lang)
            case .dot: return L10n.text(.gapMarkDot, lang: lang)
            case .symbol: return L10n.text(.gapMarkSymbol, lang: lang)
            }
        }
    }

    public enum MarkColor: String, Codable, CaseIterable, Identifiable, Sendable {
        /// Follows the menu bar's text color.
        case automatic
        case gray
        case red
        case orange
        case yellow
        case green
        case blue
        case purple

        public var id: String { rawValue }

        public func localizedTitle(lang: AppLanguage) -> String {
            switch self {
            case .automatic: return L10n.text(.gapColorAutomatic, lang: lang)
            case .gray: return L10n.text(.gapColorGray, lang: lang)
            case .red: return L10n.text(.gapColorRed, lang: lang)
            case .orange: return L10n.text(.gapColorOrange, lang: lang)
            case .yellow: return L10n.text(.gapColorYellow, lang: lang)
            case .green: return L10n.text(.gapColorGreen, lang: lang)
            case .blue: return L10n.text(.gapColorBlue, lang: lang)
            case .purple: return L10n.text(.gapColorPurple, lang: lang)
            }
        }
    }

    /// Width in points, without the spacing macOS adds around every status item.
    public static let widthRange: ClosedRange<Double> = 1...80

    /// SF Symbols offered for `Mark.symbol`.
    public static let symbolNames = [
        "star.fill", "heart.fill", "circle.fill", "diamond.fill", "bolt.fill", "leaf.fill", "flame.fill", "moon.fill",
        "chevron.left", "chevron.right", "ellipsis", "plus"
    ]

    /// Owner part of a gap's persistence key.
    static let ownerKey = "bartidy.gap"

    private static let autosavePrefix = "BarTidy.Gap."

    public let id: String
    public var width: Double
    public var mark: Mark
    public var symbolName: String
    public var color: MarkColor

    public init(
        id: String = UUID().uuidString,
        width: Double = 12,
        mark: Mark = .none,
        symbolName: String = MenuBarGap.symbolNames[0],
        color: MarkColor = .automatic
    ) {
        self.id = id
        self.width = width
        self.mark = mark
        self.symbolName = symbolName
        self.color = color
    }

    public var autosaveName: String { Self.autosavePrefix + id }

    var identity: MenuBarItemIdentity { MenuBarItemIdentity(ownerKey: Self.ownerKey, hintTitle: id) }

    /// Key in the saved rules and in the Layout Manager's draft.
    public var persistenceKey: String { identity.persistenceKey }
}

extension MenuBarItemSnapshot {
    /// True for a `MenuBarGap`, which is not an icon the user could click.
    public var isGap: Bool { identity.ownerKey == MenuBarGap.ownerKey }
}
