import Foundation
import AppKit
import ApplicationServices

/// Reads status items through Accessibility on macOS 27+, where `MenuBarAgent` renders every status item
/// out of process: there are no per-item layer-25 windows left for CGWindowList, and items collapsed into
/// the system « overflow disappear from each app's `AXExtrasMenuBar` until they are visible again.
public enum HostedMenuBarReader {
    /// Visible status item as reported by its owning app's `AXExtrasMenuBar`.
    public struct Entry: Sendable {
        public let pid: pid_t
        public let bundleID: String?
        public let ownerName: String
        /// Stable `AXIdentifier` (e.g. `com.apple.menuextra.wifi`); empty for most third-party items.
        public let identifier: String
        /// Localized `AXDescription`, used only for display.
        public let accessibilityDescription: String
        /// Frame in global CoreGraphics coordinates (origin top-left of the main display).
        public let frame: CGRect
    }

    /// Owner of the system menu extras (Wi-Fi, Control Center, Clock, Focus) on macOS 27+.
    public static let menuBarAgentBundleID = "com.apple.MenuBarAgent"

    /// High bit marks synthesized IDs so they never collide with real (small) WindowServer window numbers.
    private static let syntheticIDFlag: UInt32 = 0x8000_0000

    /// Per-app Accessibility timeout, so one hung app cannot stall a scan for the 6s system default.
    private static let messagingTimeout: Float = 0.25

    /// Shorter, because a click on the toggle waits for the answer.
    private static let appMenusTimeout: Float = 0.1

    /// Menu bar items sit within this distance of y = 0; overflowed items report positions far below it.
    private static let menuBarBandTolerance: CGFloat = 12

    /// « button; it becomes `menu-bar-overflow-indicator-expanded` while the overflow is open.
    private static let overflowIndicatorIdentifier = "menu-bar-overflow-indicator"

    private static let expandedOverflowIndicatorIdentifier = "menu-bar-overflow-indicator-expanded"

    private static let liveActivitySubrole = "AXLiveActivity"

    private static let extrasMenuBarAttribute = "AXExtrasMenuBar"

    /// How far an item's Accessibility center may be from its window's center.
    private static let pressTolerance: CGFloat = 4

    /// How long to wait for a restarted MenuBarAgent, how often to poll, and how long items need to reconnect.
    private static let restartTimeout: TimeInterval = 10

    private static let restartPollInterval: UInt64 = 250_000_000

    private static let restartSettleDelay: UInt64 = 3_000_000_000

    private static let slotWidthTolerance: CGFloat = 4

    /// FNV-1a 32-bit offset basis and prime.
    private static let fnvOffsetBasis: UInt32 = 0x811C_9DC5

    private static let fnvPrime: UInt32 = 0x0100_0193

    /// Reads every visible status item of every running app except `ownPID`.
    /// - Parameter ownPID: BarTidy's own process, whose sentinels must not be listed.
    /// - Returns: Visible items in no particular order; empty without Accessibility permission.
    public static func readVisibleEntries(excluding ownPID: pid_t) -> [Entry] {
        var entries: [Entry] = []
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier > 0 && app.processIdentifier != ownPID {
            entries.append(contentsOf: readEntries(of: app))
        }
        let slots = readBarLayout().slots
        return entries.map { entry in
            guard entry.bundleID != menuBarAgentBundleID, let slot = slot(ofIconAt: entry.frame, in: slots) else {
                return entry
            }
            return Entry(
                pid: entry.pid, bundleID: entry.bundleID, ownerName: entry.ownerName, identifier: entry.identifier,
                accessibilityDescription: entry.accessibilityDescription, frame: slot
            )
        }
    }

    /// The slot MenuBarAgent draws an icon in. An app reports its icon up to 2pt wider or narrower than that, which adds
    /// up over a whole zone.
    /// - Parameters:
    ///   - frame: The icon's frame as its app reports it.
    ///   - slots: See `BarLayout.slots`.
    /// - Returns: Nil when the slot there is of another size: while a zone closes, the app still reports the old place,
    ///   which BarTidy's collapsed spacer already covers.
    public static func slot(ofIconAt frame: CGRect, in slots: [CGRect]) -> CGRect? {
        slots.first { $0.minX <= frame.midX && frame.midX < $0.maxX && abs($0.width - frame.width) <= slotWidthTolerance }
    }

    /// Reads the visible status items of the given apps only.
    /// - Parameter pids: Apps to read.
    /// - Returns: Their visible items; empty without Accessibility permission.
    public static func readVisibleEntries(of pids: Set<pid_t>) -> [Entry] {
        NSWorkspace.shared.runningApplications
            .filter { pids.contains($0.processIdentifier) }
            .flatMap { readEntries(of: $0) }
    }

    /// Layout of MenuBarAgent's bar window, used to crop clean icon previews.
    public struct BarLayout: Sendable {
        /// Exact slot of every visible status item. When the bar is crowded, apps' own AX frames bleed 1pt
        /// into each neighbor while these slots never overlap.
        public let slots: [CGRect]
        /// Drawn extent of Live Activity pills, which paint a few points into the neighboring slot.
        public let liveActivities: [CGRect]

        public init(slots: [CGRect], liveActivities: [CGRect]) {
            self.slots = slots
            self.liveActivities = liveActivities
        }
    }

    /// Reads MenuBarAgent's slot and Live Activity frames.
    /// - Returns: The layout in global CoreGraphics coordinates; empty when unavailable.
    public static func readBarLayout() -> BarLayout {
        guard let agent = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == menuBarAgentBundleID }) else {
            return BarLayout(slots: [], liveActivities: [])
        }
        let agentElement = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(agentElement, messagingTimeout)
        let windows = (attribute(agentElement, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        var slots: [CGRect] = []
        var liveActivities: [CGRect] = []
        for element in windows.flatMap(children(of:)) {
            guard let frame = frame(of: element), isVisibleInMenuBar(frame) else {
                continue
            }
            if string(element, kAXSubroleAttribute) == liveActivitySubrole {
                // The pill's expanded image is drawn wider than the pill element itself.
                liveActivities.append(children(of: element).compactMap(Self.frame(of:)).reduce(frame) { $0.union($1) })
            } else if string(element, kAXRoleAttribute) == (kAXGroupRole as String) {
                slots.append(frame)
            }
        }
        return BarLayout(slots: slots, liveActivities: liveActivities)
    }

    /// Whether MenuBarAgent draws an icon of `bundleID` right now. An app's own extras bar keeps listing an icon that
    /// MenuBarAgent has removed, so this looks at the agent's slots.
    public static func isIconDrawn(bundleID: String) -> Bool {
        let apps = NSWorkspace.shared.runningApplications
        guard let agent = apps.first(where: { $0.bundleIdentifier == menuBarAgentBundleID }),
              let owner = apps.first(where: { $0.bundleIdentifier == bundleID }) else {
            return false
        }
        let agentElement = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(agentElement, messagingTimeout)
        let windows = (attribute(agentElement, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        return windows.flatMap(children(of:)).flatMap(children(of:)).contains { item in
            var pid: pid_t = 0
            return AXUIElementGetPid(item, &pid) == .success && pid == owner.processIdentifier
        }
    }

    /// Opens or closes the system « overflow. While open, every folded item is laid out in the menu bar and
    /// reported by Accessibility like a visible one.
    /// - Parameter expanded: Desired state.
    /// - Returns: True when the state changed; false without a « button or when it already matched.
    @discardableResult
    public static func setOverflowExpanded(_ expanded: Bool) -> Bool {
        guard let indicator = overflowIndicator() else {
            return false
        }
        let isExpanded = string(indicator, kAXIdentifierAttribute) == expandedOverflowIndicatorIdentifier
        guard isExpanded != expanded else {
            return false
        }
        return AXUIElementPerformAction(indicator, kAXPressAction as CFString) == .success
    }

    /// Restarts MenuBarAgent. It reads its saved item positions only when it starts, so a rewritten layout
    /// shows up after a restart. launchd relaunches the agent and every running app's items reconnect.
    /// - Returns: True when a new agent is running and exposes its extras bar again.
    public static func restartMenuBarAgent() async -> Bool {
        guard let old = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == menuBarAgentBundleID }),
              kill(old.processIdentifier, SIGTERM) == 0 else {
            return false
        }
        let deadline = Date().addingTimeInterval(restartTimeout)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: restartPollInterval)
            guard let current = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == menuBarAgentBundleID }),
                  current.processIdentifier != old.processIdentifier else {
                continue
            }
            let appElement = AXUIElementCreateApplication(current.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
            if element(appElement, extrasMenuBarAttribute) != nil {
                // Let the apps' items reconnect before anyone scans the bar.
                try? await Task.sleep(nanoseconds: restartSettleDelay)
                return true
            }
        }
        return false
    }

    /// Where the menus of the app that owns the menu bar end.
    /// - Returns: The right edge of its last menu, or nil without Accessibility permission or when BarTidy owns the bar.
    public static func appMenusTrailingEdge() -> CGFloat? {
        guard let app = NSWorkspace.shared.menuBarOwningApplication, app.processIdentifier != getpid() else {
            return nil
        }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, appMenusTimeout)
        return element(appElement, kAXMenuBarAttribute).flatMap { children(of: $0).last }.flatMap(frame(of:))?.maxX
    }

    /// Whether MenuBarAgent currently shows the « button, i.e. some items are folded away.
    public static func hasOverflow() -> Bool {
        overflowIndicator() != nil
    }

    /// Folded icons that MenuBarAgent keeps stacked under the « button, where they still receive the cursor.
    public struct OverflowStack: Sendable {
        /// Area of the « button and the icons under it, in global CoreGraphics coordinates.
        public let frame: CGRect
        /// Apps owning those icons.
        public let pids: Set<pid_t>

        public init(frame: CGRect, pids: Set<pid_t>) {
            self.frame = frame
            self.pids = pids
        }
    }

    /// Reads the icons stacked under the « button.
    /// - Returns: The stack, or nil when nothing is folded behind «.
    public static func readOverflowStack() -> OverflowStack? {
        guard let indicator = overflowIndicator(), let indicatorFrame = frame(of: indicator),
              let agent = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == menuBarAgentBundleID }) else {
            return nil
        }
        let agentElement = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(agentElement, messagingTimeout)
        let windows = (attribute(agentElement, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        var area = indicatorFrame
        var pids: Set<pid_t> = []
        for slot in windows.flatMap(children(of:)) {
            guard let slotFrame = frame(of: slot), isVisibleInMenuBar(slotFrame),
                  slotFrame.minX <= indicatorFrame.midX, indicatorFrame.midX <= slotFrame.maxX else {
                continue
            }
            for item in children(of: slot) {
                var pid: pid_t = 0
                if AXUIElementGetPid(item, &pid) == .success, pid != agent.processIdentifier {
                    pids.insert(pid)
                    area = area.union(slotFrame)
                }
            }
        }
        return pids.isEmpty ? nil : OverflowStack(frame: area, pids: pids)
    }

    /// The « button in MenuBarAgent's extras bar.
    private static func overflowIndicator() -> AXUIElement? {
        guard let agent = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == menuBarAgentBundleID }) else {
            return nil
        }
        let appElement = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        guard let bar = element(appElement, extrasMenuBarAttribute) else {
            return nil
        }
        let candidates = children(of: bar).flatMap { child in
            string(child, kAXRoleAttribute) == (kAXGroupRole as String) ? children(of: child) : [child]
        }
        return candidates.first { (string($0, kAXIdentifierAttribute) ?? "").hasPrefix(overflowIndicatorIdentifier) }
    }

    /// Builds a stable ID for an item from its process and persistence key, so the same item keeps the
    /// same ID across scans while BarTidy's per-batch window-ID bookkeeping keeps working.
    /// - Parameters:
    ///   - pid: Owning process.
    ///   - persistenceKey: The item's `MenuBarItemIdentity.persistenceKey`.
    /// - Returns: An ID with the synthetic flag set.
    public static func syntheticWindowID(pid: pid_t, persistenceKey: String) -> CGWindowID {
        var hash = fnvOffsetBasis
        for byte in "\(pid)|\(persistenceKey)".utf8 {
            hash = (hash ^ UInt32(byte)) &* fnvPrime
        }
        return syntheticIDFlag | (hash & ~syntheticIDFlag)
    }

    /// macOS 26: finds the Accessibility item drawn by a status window, whose WindowServer owner is always
    /// Control Center. The window must contain the item's center; the nearest center wins between neighbors.
    /// - Parameters:
    ///   - windowFrame: Status window frame in global CoreGraphics coordinates.
    ///   - itemFrames: `Entry.frame` of every candidate item.
    /// - Returns: Index of the matching frame, or nil when no item sits inside the window.
    public static func indexOfItem(drawnBy windowFrame: CGRect, in itemFrames: [CGRect]) -> Int? {
        let candidates = itemFrames.indices.filter { index in
            let frame = itemFrames[index]
            return windowFrame.minX <= frame.midX && frame.midX <= windowFrame.maxX
                && abs(frame.midY - windowFrame.midY) <= menuBarBandTolerance
        }
        return candidates.min { abs(itemFrames[$0].midX - windowFrame.midX) < abs(itemFrames[$1].midX - windowFrame.midX) }
    }

    /// Whether `windowID` was produced by `syntheticWindowID(pid:persistenceKey:)`.
    /// - Parameter windowID: ID taken from a `MenuBarItemSnapshot`.
    /// - Returns: True for synthesized IDs.
    public static func isSynthetic(_ windowID: CGWindowID) -> Bool {
        windowID & syntheticIDFlag != 0
    }

    /// Reads the visible status items exposed by one app.
    /// - Parameter app: Running application to query.
    /// - Returns: Its visible items, or an empty array when it has no extras menu bar.
    private static func readEntries(of app: NSRunningApplication) -> [Entry] {
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        guard let bar = element(appElement, extrasMenuBarAttribute) else {
            return []
        }
        let ownerName = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        return menuBarItems(in: bar).compactMap { item in
            guard let frame = frame(of: item), isVisibleInMenuBar(frame) else {
                return nil
            }
            return Entry(
                pid: app.processIdentifier,
                bundleID: app.bundleIdentifier,
                ownerName: ownerName,
                identifier: string(item, kAXIdentifierAttribute) ?? "",
                accessibilityDescription: string(item, kAXDescriptionAttribute) ?? "",
                frame: frame
            )
        }
    }

    /// Presses a status item through Accessibility, which also reaches one macOS does not draw.
    /// - Parameters:
    ///   - pid: Process owning the item.
    ///   - itemFrame: Frame of the item's window; the item at the same center is pressed.
    /// - Returns: False when no item is there.
    static func pressItem(of pid: pid_t, at itemFrame: CGRect) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        guard let bar = element(appElement, extrasMenuBarAttribute),
              let item = menuBarItems(in: bar).first(where: { frame(of: $0).map { abs($0.midX - itemFrame.midX) <= pressTolerance } ?? false }) else {
            return false
        }
        AXUIElementSetMessagingTimeout(item, messagingTimeout)
        let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        // An app that opens a menu answers only after the menu closes, so a timeout counts as pressed.
        return result == .success || result == .cannotComplete
    }

    /// Flattens the extras bar children: MenuBarAgent wraps each system item in an `AXGroup` hosting view.
    /// - Parameter bar: The app's `AXExtrasMenuBar` element.
    /// - Returns: Movable status items, excluding the « overflow button and Live Activity pills.
    private static func menuBarItems(in bar: AXUIElement) -> [AXUIElement] {
        var items: [AXUIElement] = []
        for child in children(of: bar) {
            if string(child, kAXRoleAttribute) == (kAXGroupRole as String) {
                items.append(contentsOf: children(of: child).filter { string($0, kAXRoleAttribute) == (kAXMenuBarItemRole as String) })
            } else {
                items.append(child)
            }
        }
        return items.filter { item in
            string(item, kAXSubroleAttribute) != liveActivitySubrole
                && !(string(item, kAXIdentifierAttribute) ?? "").hasPrefix(overflowIndicatorIdentifier)
        }
    }

    /// Whether an AX frame lies in the top menu bar band with realistic status item dimensions.
    /// - Parameter frame: Frame in global CoreGraphics coordinates.
    /// - Returns: False for overflowed or degenerate items.
    private static func isVisibleInMenuBar(_ frame: CGRect) -> Bool {
        abs(frame.minY) <= menuBarBandTolerance && frame.width > 1 && frame.height > 1
    }

    /// Reads an element's frame from its position and size attributes.
    /// - Parameter element: Accessibility element.
    /// - Returns: Frame in global CoreGraphics coordinates, or nil if either attribute is unavailable.
    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let positionValue = attribute(element, kAXPositionAttribute),
              let sizeValue = attribute(element, kAXSizeAttribute),
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return nil
        }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }

    /// Reads an element's children.
    /// - Parameter element: Accessibility element.
    /// - Returns: Children, or an empty array.
    private static func children(of element: AXUIElement) -> [AXUIElement] {
        (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    /// Reads an element-valued attribute.
    /// - Parameters:
    ///   - element: Accessibility element.
    ///   - name: Attribute name.
    /// - Returns: The element, or nil.
    private static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    /// Reads a string-valued attribute.
    /// - Parameters:
    ///   - element: Accessibility element.
    ///   - name: Attribute name.
    /// - Returns: The string, or nil.
    private static func string(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name) as? String
    }

    /// Reads a raw attribute value.
    /// - Parameters:
    ///   - element: Accessibility element.
    ///   - name: Attribute name.
    /// - Returns: The value, or nil when unsupported, missing, or timed out.
    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }
}
