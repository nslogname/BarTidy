import Foundation

/// Left-to-right order of the icons in one zone up to macOS 26, taken from their frames.
public enum LiveOrder {
    /// While app menus cover part of a zone, macOS 26 moves the icons it does not draw to the left of the others.
    /// They return to their places later, so the last order without covered icons is used until then.
    /// - Parameters:
    ///   - items: The icons of one zone.
    ///   - settledKeys: Persistence keys, left to right, from the last scan without covered icons.
    /// - Returns: The icons, left to right.
    public static func sorted(_ items: [MenuBarItemSnapshot], settledKeys: [String]) -> [MenuBarItemSnapshot] {
        let byFrame = items.sorted { ($0.frame.minX, $0.windowID) < ($1.frame.minX, $1.windowID) }
        guard items.contains(where: \.isCoveredByMenus) else {
            return byFrame
        }
        let ranks = Dictionary(settledKeys.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let known = byFrame.filter { ranks[$0.id] != nil }.sorted { ranks[$0.id, default: 0] < ranks[$1.id, default: 0] }
        return byFrame.filter { ranks[$0.id] == nil } + known
    }
}
