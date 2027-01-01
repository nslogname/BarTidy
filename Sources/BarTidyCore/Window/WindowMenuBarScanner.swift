import AppKit
import CoreGraphics

/// macOS 14–26：从窗口列表扫描图标，每个图标是一个独立窗口。
public final class WindowMenuBarScanner {
    /// 菜单栏图标的窗口层级（`kCGStatusWindowLevel`）。
    static let statusWindowLayer = 25

    private static let controlCenterBundleID = "com.apple.controlcenter"

    /// 层级相同但不是图标的系统窗口。
    private static let ignoredOwnerNames: Set<String> = [
        "Window Server",
        "WindowManager",
        "AccessibilityVisualsAgent"
    ]

    /// 系统不允许 ⌘ 拖动的控制中心图标。
    private static let immovableControlCenterTitles: Set<String> = [
        "Clock",
        "BentoBox",
        SystemMenuItems.macOS26ControlCenterTitle,
        "Siri",
        "NotificationCenter"
    ]

    /// macOS 26：窗口的真正主人。
    private var windowOwners = StatusWindowOwners()
    /// 被间隔器推出过屏幕的窗口，一定是真图标。被应用菜单盖住的图标不会画出来，靠它和幽灵窗口区分。
    private var pushedWindows: Set<CGWindowID> = []

    public init() {}

    public static func isImmovableControlCenterItem(title: String) -> Bool {
        immovableControlCenterTitles.contains(title)
    }

    /// 图标此刻的位置。
    @Sendable public static func liveFrame(of item: MenuBarItemSnapshot) -> CGRect? {
        CGSBridge.shared.screenRect(for: item.windowID) ?? item.frame
    }

    /// - Parameter ownWindowIDs: BarTidy 自己的间隔器窗口，不列出。
    /// - Returns: 从右到左排列的图标。
    public func scan(
        geometry: SpacerGeometry,
        language: AppLanguage = .system,
        ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
        ownWindowIDs: Set<CGWindowID> = []
    ) -> [MenuBarItemSnapshot] {
        // 隐藏的图标在屏幕外，所以要列出全部窗口。
        guard let rawList = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        // 睡眠唤醒或重开应用时，运行列表里可能短暂出现重复或为 -1 的 PID。
        let runningAppsByPID: [pid_t: NSRunningApplication] = Dictionary(
            NSWorkspace.shared.runningApplications.compactMap { app in
                app.processIdentifier > 0 ? (app.processIdentifier, app) : nil
            },
            uniquingKeysWith: { existing, candidate in
                existing.isTerminated && !candidate.isTerminated ? candidate : existing
            }
        )

        var collected: [RawMenuItem] = []
        let resolvesOwners = WindowMenuBarTraits.current.controlCenterOwnsWindows && AXIsProcessTrusted()
        var accessibilityItems: [AccessibilityItems.Entry]?
        var seenOwnedWindows: Set<CGWindowID> = []
        var seenPushedWindows: Set<CGWindowID> = []
        defer {
            if resolvesOwners {
                windowOwners.keepOnly(seenOwnedWindows)
            }
        }

        for info in rawList {
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  layer == Self.statusWindowLayer else {
                continue
            }
            guard let windowNumber = info[kCGWindowNumber as String] as? UInt32 else {
                continue
            }
            if ownWindowIDs.contains(windowNumber) {
                continue
            }
            guard let pidNum = info[kCGWindowOwnerPID as String] as? Int32 else {
                continue
            }
            if pidNum == ownPID {
                continue
            }

            let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? "Unknown"
            if Self.ignoredOwnerNames.contains(ownerName) {
                continue
            }

            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            if alpha <= 0.01 {
                continue
            }

            let isOnscreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
            let title = (info[kCGWindowName as String] as? String) ?? ""

            var frame = CGRect.zero
            if let cgsRect = CGSBridge.shared.screenRect(for: windowNumber), cgsRect.width > 0, cgsRect.height > 0 {
                frame = cgsRect
            } else if let boundsDict = info[kCGWindowBounds as String] as? NSDictionary {
                CGRectMakeWithDictionaryRepresentation(boundsDict, &frame)
            }

            // 只要贴着屏幕顶部、大小像图标的窗口。
            if frame.minY > 12 || frame.minY < -12 {
                continue
            }
            if frame.width <= 1 || frame.height <= 1 || frame.height > 64 || frame.width > 500 {
                continue
            }

            let offscreen = SectionClassifier.isOffscreen(frame: frame, screenBounds: geometry.screenBounds)

            // 位置在屏幕内却没有画出来的是幽灵窗口，如关掉的控制中心模块；被间隔器推出去过的才是真图标。
            let wasPushed = offscreen || pushedWindows.contains(windowNumber)
            if !isOnscreen && !wasPushed {
                continue
            }
            if wasPushed {
                seenPushedWindows.insert(windowNumber)
            }
            let isCovered = !isOnscreen && !offscreen
            // 显示区里被菜单盖住的图标没有分区可以展开，不列出。
            if isCovered && SectionClassifier.classify(itemFrame: frame, geometry: geometry) == .shown {
                continue
            }

            var sourcePID = pidNum
            if resolvesOwners, Self.isControlCenter(runningAppsByPID[pidNum], ownerName: ownerName) {
                if accessibilityItems == nil {
                    accessibilityItems = AccessibilityItems.readVisible(excluding: 0)
                }
                seenOwnedWindows.insert(windowNumber)
                // 认不出主人的窗口宁可不列，也不算到控制中心头上，免得规则移错图标。
                guard let resolved = resolveSourcePID(of: windowNumber, frame: frame, items: accessibilityItems ?? [], running: runningAppsByPID),
                      resolved != ownPID else {
                    continue
                }
                sourcePID = resolved
            }

            let app = runningAppsByPID[sourcePID]
            let bundleID = app?.bundleIdentifier
            let isControlCenter = sourcePID == pidNum
                ? Self.isControlCenter(app, ownerName: ownerName)
                : bundleID?.lowercased() == Self.controlCenterBundleID

            // 控制中心的模块在隐藏时被关掉，之后就是幽灵窗口。
            if isCovered && isControlCenter {
                continue
            }

            let isImmovable = isControlCenter && Self.isImmovableControlCenterItem(title: title)

            collected.append(RawMenuItem(
                windowID: windowNumber,
                pid: sourcePID,
                bundleID: bundleID,
                ownerName: app?.localizedName ?? ownerName,
                title: title,
                frame: frame,
                isOffscreen: offscreen || isCovered,
                isSystemImmovable: isImmovable,
                isControlCenter: isControlCenter,
                isCoveredByMenus: isCovered
            ))
        }
        pushedWindows = seenPushedWindows

        return MenuItemSnapshots.build(from: collected, language: language) { item in
            SectionClassifier.classify(itemFrame: item.frame, geometry: geometry)
        }
    }

    private static func isControlCenter(_ app: NSRunningApplication?, ownerName: String) -> Bool {
        app?.bundleIdentifier?.lowercased() == controlCenterBundleID
            || ownerName == "Control Center"
            || ownerName == "控制中心"
    }

    /// macOS 26：窗口都归控制中心所有，按位置对照各应用上报的图标找出真正的应用。
    /// - Returns: 无法确定时为 nil。
    private func resolveSourcePID(
        of windowID: CGWindowID, frame: CGRect, items: [AccessibilityItems.Entry], running: [pid_t: NSRunningApplication]
    ) -> pid_t? {
        let found = AccessibilityItems.indexOfItem(drawnBy: frame, in: items.map(\.frame)).map { items[$0].pid }
        return windowOwners.owner(of: windowID, found: found) { running[$0] != nil }
    }
}
