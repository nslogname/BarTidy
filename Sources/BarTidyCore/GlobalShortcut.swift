import Foundation

/// A key combination that works while any app is in front.
public struct GlobalShortcut: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    /// Virtual key code, the same for a key's position on every keyboard layout.
    public let keyCode: Int
    public let modifiers: Modifiers
    /// What the key typed without modifiers when the shortcut was recorded; only for display.
    public let character: String

    public init(keyCode: Int, modifiers: Modifiers, character: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.character = character
    }

    /// Names of keys that type nothing readable, by virtual key code.
    private static let keyNames: [Int: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    private static let functionKeyNames: [Int: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
    ]

    /// Whether the combination can be taken from every app: anything else would be needed for typing.
    public var isUsable: Bool {
        !modifiers.isDisjoint(with: [.control, .option, .command]) || Self.functionKeyNames[keyCode] != nil
    }

    /// Text like "⌃⌥B", with the modifiers in the order macOS uses in menus.
    public var displayName: String {
        let symbols: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let key = Self.functionKeyNames[keyCode] ?? Self.keyNames[keyCode] ?? character.uppercased()
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }
}
