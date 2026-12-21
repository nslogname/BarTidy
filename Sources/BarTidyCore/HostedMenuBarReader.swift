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

    /// Menu bar items sit within this distance of y = 0; overflowed items report positions far below it.
    private static let menuBarBandTolerance: CGFloat = 12

    /// « button; it becomes `menu-bar-overflow-indicator-expanded` while the overflow is open.
    private static let overflowIndicatorIdentifier = "menu-bar-overflow-indicator"

    private static let expandedOverflowIndicatorIdentifier = "menu-bar-overflow-indicator-expanded"

    private static let liveActivitySubrole = "AXLiveActivity"

    private static let extrasMenuBarAttribute = "AXExtrasMenuBar"

    /// How long to wait for a restarted MenuBarAgent, how often to poll, and how long items need to reconnect.
    private static let restartTimeout: TimeInterval = 10

    private static let restartPollInterval: UInt64 = 250_000_000

    private static let restartSettleDelay: UInt64 = 3_000_000_000

    /// FNV-1a 32-bit offset basis and prime.
    private static let fnvOffsetBasis: UInt32 = 0x811C_9DC5

    private static let fnvPrime: UInt32 = 0x0100_0193

    /// Reads every visible status item of every running app except `ownPID`.
    /// - Parameter ownPID: BarTidy's own process, whose sentinels must not be listed.
    /// - Returns: Visible items in no particular order; empty without Accessibility permission.
    public static func readVisibleEntries(excluding ownPID: pid_t, owners: Set<pid_t>? = nil,
                                          screens: [CGRect]? = nil) -> [Entry] {
        var entries: [Entry] = []
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier > 0 && app.processIdentifier != ownPID {
            if let owners, !owners.contains(app.processIdentifier), app.bundleIdentifier != menuBarAgentBundleID {
                continue
            }
            entries.append(contentsOf: readEntries(of: app, screens: screens))
        }
        return entries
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
    }

    /// One MenuBarAgent slot, including items BarTidy has folded behind a collapsed spacer.
    /// The owning app's extras bar may already be gone, but the slot still carries that app's pid.
    public struct HostedSlot: Sendable, Equatable {
        public let pid: pid_t
        public let frame: CGRect
        public let barFrame: CGRect
        public let identifier: String
        public let role: String
        public let title: String

        public init(pid: pid_t, frame: CGRect, barFrame: CGRect, identifier: String, role: String, title: String) {
            self.pid = pid
            self.frame = frame
            self.barFrame = barFrame
            self.identifier = identifier
            self.role = role
            self.title = title
        }
    }

    /// Status items wider than this are BarTidy spacers, not app icons.
    private static let hostedSlotMaxWidth: CGFloat = 200

    /// Reads every MenuBarAgent slot on every display, including items hidden by a collapsed spacer.
    /// - Returns: Slots whose pid is the owning app, not MenuBarAgent.
    public static func readHostedSlots() -> [HostedSlot] {
        readHostedSlots(includingWideSlots: false)
    }

    /// - Parameter includingWideSlots: When true, collapsed spacers wider than an app icon are kept.
    ///   Geometry and hide repair need those frames; icon identity still ignores them.
    public static func readHostedSlots(includingWideSlots: Bool, owner: pid_t? = nil) -> [HostedSlot] {
        guard let agent = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == menuBarAgentBundleID }) else {
            return []
        }
        let agentElement = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(agentElement, messagingTimeout)
        let windows = (attribute(agentElement, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        var slots: [HostedSlot] = []
        for window in windows {
            guard let barFrame = frame(of: window) else { continue }
            for child in children(of: window) {
                guard let slotFrame = frame(of: child),
                      isVisibleInMenuBar(slotFrame, barFrame: barFrame),
                      includingWideSlots || slotFrame.width <= hostedSlotMaxWidth else {
                    continue
                }
                let nested = children(of: child)
                let target = nested.first ?? child
                var pid: pid_t = 0
                AXUIElementGetPid(target, &pid)
                if pid == 0 || pid == agent.processIdentifier {
                    AXUIElementGetPid(child, &pid)
                }
                guard pid > 0, pid != agent.processIdentifier, owner == nil || owner == pid else { continue }
                let identifier = string(target, kAXIdentifierAttribute) ?? string(child, kAXIdentifierAttribute) ?? ""
                if identifier.hasPrefix(overflowIndicatorIdentifier) {
                    continue
                }
                if string(child, kAXSubroleAttribute) == liveActivitySubrole
                    || string(target, kAXSubroleAttribute) == liveActivitySubrole {
                    continue
                }
                let role = string(target, kAXRoleAttribute) ?? ""
                let title = string(target, kAXTitleAttribute) ?? ""
                slots.append(HostedSlot(
                    pid: pid,
                    frame: slotFrame,
                    barFrame: barFrame,
                    identifier: identifier,
                    role: role,
                    title: title
                ))
            }
        }
        return slots
    }

    /// Frames of one app's status items, right to left, on each menu bar that still hosts them.
    /// Identity is the owning pid, so two apps with the same icon stay distinct.
    /// - Parameters:
    ///   - pid: Owning process of the watched item.
    ///   - itemIndex: Right-to-left index among that process's items.
    ///   - slots: Result of `readHostedSlots()`.
    /// - Returns: Candidate frames paired with the menu bar window that contains them.
    public static func frames(forPID pid: pid_t, itemIndex: Int, slots: [HostedSlot]) -> [(frame: CGRect, barFrame: CGRect)] {
        let grouped = Dictionary(grouping: slots.filter { $0.pid == pid }) { slot in
            "\(slot.barFrame.minX),\(slot.barFrame.minY),\(slot.barFrame.width),\(slot.barFrame.height)"
        }
        return grouped.values.compactMap { group in
            let ordered = group.sorted { lhs, rhs in
                if lhs.frame.maxX != rhs.frame.maxX {
                    return lhs.frame.maxX > rhs.frame.maxX
                }
                return lhs.frame.minX > rhs.frame.minX
            }
            guard itemIndex >= 0, itemIndex < ordered.count else { return nil }
            let slot = ordered[itemIndex]
            return (slot.frame, slot.barFrame)
        }
    }

    /// Badge or label drawn on the hosted item, taken from the active bar's button rather than the app name.
    /// Two processes with the same icon keep separate signals because the lookup is by pid.
    public static func signal(forPID pid: pid_t, itemIndex: Int, slots: [HostedSlot]) -> String? {
        let grouped = Dictionary(grouping: slots.filter { $0.pid == pid }) { slot in
            "\(slot.barFrame.minX),\(slot.barFrame.minY),\(slot.barFrame.width),\(slot.barFrame.height)"
        }
        let titles = grouped.values.compactMap { group -> (barMinX: CGFloat, title: String)? in
            let ordered = group.sorted { lhs, rhs in
                if lhs.frame.maxX != rhs.frame.maxX {
                    return lhs.frame.maxX > rhs.frame.maxX
                }
                return lhs.frame.minX > rhs.frame.minX
            }
            guard itemIndex >= 0, itemIndex < ordered.count else { return nil }
            let slot = ordered[itemIndex]
            let title = slot.title.trimmingCharacters(in: .whitespacesAndNewlines)
            // Inactive displays often report the app name on an AXApplication wrapper.
            // The active bar's AXButton title is the badge or label actually drawn on the icon.
            guard slot.role == "AXButton", !title.isEmpty else { return nil }
            return (slot.barFrame.minX, title)
        }
        return titles.sorted { $0.barMinX < $1.barMinX }.first?.title
    }

    /// A Dock badge belongs to an app, not a status item. Reject shared application
    /// paths instead of attributing another process's unread count to a watched item.
    public static func dockBadges(for pids: Set<pid_t>) -> [pid_t: String] {
        guard !pids.isEmpty else { return [:] }
        let apps = NSWorkspace.shared.runningApplications
        guard let dock = apps.first(where: { $0.bundleIdentifier == "com.apple.dock" }) else { return [:] }
        let byURL = Dictionary(grouping: apps, by: { $0.bundleURL?.standardizedFileURL })
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, messagingTimeout)
        var result: [pid_t: String] = [:]
        for item in children(of: root).flatMap({ children(of: $0) }) {
            guard string(item, kAXSubroleAttribute) == "AXApplicationDockItem",
                  let url = attribute(item, kAXURLAttribute) as? URL,
                  let owners = byURL[url.standardizedFileURL], owners.count == 1,
                  let pid = owners.first?.processIdentifier, pids.contains(pid) else { continue }
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(item, "AXStatusLabel" as CFString, &value)
            if error == .noValue { result[pid] = "" }
            if error == .success, let label = value as? String { result[pid] = label }
        }
        return result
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
        for window in windows {
            guard let barFrame = frame(of: window) else { continue }
            for element in children(of: window) {
                guard let frame = frame(of: element), isVisibleInMenuBar(frame, barFrame: barFrame) else {
                    continue
                }
                if string(element, kAXSubroleAttribute) == liveActivitySubrole {
                    // The pill's expanded image is drawn wider than the pill element itself.
                    liveActivities.append(children(of: element).compactMap(Self.frame(of:)).reduce(frame) { $0.union($1) })
                } else if string(element, kAXRoleAttribute) == (kAXGroupRole as String) {
                    slots.append(frame)
                }
            }
        }
        return BarLayout(slots: slots, liveActivities: liveActivities)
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

    /// Whether MenuBarAgent currently shows the « button, i.e. some items are folded away.
    public static func hasOverflow() -> Bool {
        overflowIndicator() != nil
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
    private static func readEntries(of app: NSRunningApplication, screens: [CGRect]? = nil) -> [Entry] {
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        guard let bar = element(appElement, extrasMenuBarAttribute) else {
            return []
        }
        let ownerName = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        return menuBarItems(in: bar).compactMap { item in
            guard let frame = frame(of: item),
                  screens.map({ DisplayGeometry.isInAnyMenuBarBand(frame, screens: $0) }) ?? isVisibleInMenuBar(frame) else {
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

    /// Whether an AX frame lies in a menu bar band with realistic status item dimensions.
    /// Uses the containing bar when known, otherwise any attached display, so a secondary
    /// bar at y = ±13 or y = ±982 is kept and a slot from another bar is not mixed in.
    /// - Parameters:
    ///   - frame: Frame in global CoreGraphics coordinates.
    ///   - barFrame: Menu bar window that should contain the item, if known.
    /// - Returns: False for overflowed or degenerate items.
    public static func isVisibleInMenuBar(_ frame: CGRect, barFrame: CGRect? = nil) -> Bool {
        guard frame.width > 1, frame.height > 1 else { return false }
        if let barFrame {
            return DisplayGeometry.itemBelongs(to: barFrame, item: frame)
        }
        let screens = DisplayGeometry.currentScreenBoundsCG()
        if !screens.isEmpty {
            return DisplayGeometry.isInAnyMenuBarBand(frame, screens: screens)
        }
        return abs(frame.minY) <= menuBarBandTolerance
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
