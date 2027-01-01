import BarTidyCore

/// macOS 14–26：扫描图标，以及等间隔器就位后再扫描。
@MainActor
final class WindowItemList {
    private static let pollInterval: UInt64 = 20_000_000
    private static let pollCount = 25

    private unowned let context: any MenuBarContext
    private let zoneItems: ZoneItems
    private let scanner = WindowMenuBarScanner()

    init(context: any MenuBarContext, zoneItems: ZoneItems) {
        self.context = context
        self.zoneItems = zoneItems
    }

    func scan() -> [MenuBarItemSnapshot] {
        scanner.scan(geometry: zoneItems.geometry(), language: context.preferences.language, ownWindowIDs: zoneItems.windowIDs)
    }

    /// 可以 ⌘ 拖动的图标。被应用菜单盖住的不行，拖动会点中那些菜单。
    func scanMovable() -> [MenuBarItemSnapshot] {
        scan().filter { !$0.isCoveredByMenus }
    }

    func waitForSpacers(atLeast minimum: UInt64) async {
        try? await Task.sleep(nanoseconds: minimum)
        for _ in 0..<Self.pollCount where !SectionClassifier.hasSettled(zoneItems.geometry()) {
            try? await Task.sleep(nanoseconds: Self.pollInterval)
        }
    }
}
