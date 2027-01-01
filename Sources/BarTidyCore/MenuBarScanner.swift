import Foundation
import AppKit
import CoreGraphics

/// Discovers all third-party and system menu bar status items (`kCGWindowLayer == 25`)
/// without requiring Accessibility for basic enumeration.
public final class MenuBarScanner {
    /// Standard macOS status item window layer (`kCGStatusWindowLevel` = 25).
    public static let statusWindowLayer = 25

    /// Known system owner names that represent non-interactive window chrome rather than status items.
    private static let ignoredOwnerNames: Set<String> = [
        "Window Server",
        "WindowManager",
        "AccessibilityVisualsAgent"
    ]

    /// Window title of Control Center itself on macOS 26; earlier versions use "BentoBox".
    private static let macOS26ControlCenterTitle = "BentoBox-0"

    /// Control Center / system items that macOS refuses to move via Cmd+Drag.
    private static let immovableControlCenterTitles: Set<String> = [
        "Clock",
        "BentoBox",
        macOS26ControlCenterTitle,
        "Siri",
        "NotificationCenter"
    ]

    /// Localized keys and SF Symbols for macOS Control Center sub-items.
    private static let controlCenterMeta: [String: (key: L10nKey, symbol: String)] = [
        "Clock": (.sysClock, "clock"),
        "BentoBox": (.sysControlCenter, "switch.2"),
        macOS26ControlCenterTitle: (.sysControlCenter, "switch.2"),
        "WiFi": (.sysWiFi, "wifi"),
        "Battery": (.sysBattery, "battery.100"),
        "Sound": (.sysSound, "speaker.wave.2"),
        "Bluetooth": (.sysBluetooth, "antenna.radiowaves.left.and.right"),
        "FocusModes": (.sysFocusModes, "moon.fill"),
        "NowPlaying": (.sysNowPlaying, "play.circle"),
        "ScreenMirroring": (.sysScreenMirroring, "rectangle.on.rectangle"),
        "Display": (.sysDisplay, "sun.max"),
        "AirDrop": (.sysAirDrop, "airplayaudio"),
        "KeyboardBrightness": (.sysKeyboardBrightness, "light.max"),
        "UserSwitcher": (.sysUserSwitcher, "person.crop.circle"),
        "AccessibilityShortcuts": (.sysAccessibilityShortcuts, "accessibility"),
        "Hearing": (.sysHearing, "ear"),
        // The menu bar item of the Shortcuts app; macOS puts it in Control Center.
        "Shortcuts": (.sysShortcuts, "square.2.layers.3d")
    ]

    private static let systemUIServerBundleID = "com.apple.systemuiserver"

    /// Localized keys and SF Symbols for the extras SystemUIServer shows, keyed by window title.
    private static let systemUIServerMeta: [String: (key: L10nKey, symbol: String)] = [
        "TimeMachineMenuExtra.TMMenuExtraHost": (.sysTimeMachine, "clock.arrow.circlepath"),
        // macOS 26
        "com.apple.menuextra.TimeMachine": (.sysTimeMachine, "clock.arrow.circlepath")
    ]

    /// macOS 27+ MenuBarAgent system extras, keyed by their stable `AXIdentifier`.
    private static let hostedSystemMeta: [String: (key: L10nKey, symbol: String)] = [
        "com.apple.menuextra.clock": (.sysClock, "clock"),
        "com.apple.menuextra.controlcenter": (.sysControlCenter, "switch.2"),
        "com.apple.menuextra.wifi": (.sysWiFi, "wifi"),
        "com.apple.menuextra.focusmode": (.sysFocusModes, "moon.fill")
    ]

    /// macOS 27+ system extras that macOS refuses to move via Cmd+Drag.
    private static let hostedImmovableIdentifiers: Set<String> = [
        "com.apple.menuextra.clock",
        "com.apple.menuextra.controlcenter"
    ]

    /// Stands for a system extra BarTidy has no name for. Must differ from Control Center's own symbol.
    private static let genericSystemSymbol = "menubar.rectangle"

    /// Whether macOS refuses to move a Control Center item (up to macOS 26).
    /// - Parameter title: Window title of the item.
    public static func isImmovableControlCenterItem(title: String) -> Bool {
        immovableControlCenterTitles.contains(title)
    }

    /// Name and SF Symbol of a system item BarTidy knows.
    /// - Parameters:
    ///   - isControlCenter: Whether Control Center (or MenuBarAgent on macOS 27+) shows the item.
    ///   - bundleID: Bundle ID of the app that shows the item.
    ///   - title: Window title or `AXIdentifier`.
    /// - Returns: Nil for unknown system items and for other apps.
    public static func systemItemMeta(isControlCenter: Bool, bundleID: String?, title: String) -> (key: L10nKey, symbol: String)? {
        if isControlCenter {
            return controlCenterMeta[title] ?? hostedSystemMeta[title]
        }
        return bundleID == systemUIServerBundleID ? systemUIServerMeta[title] : nil
    }

    /// Raw status item gathered from either CGWindowList (macOS 14-26) or Accessibility (macOS 27+).
    private struct RawItem {
        /// Real WindowServer window; nil for hosted items, which get a synthetic ID once their identity is known.
        let windowID: CGWindowID?
        let pid: pid_t
        let bundleID: String?
        let ownerName: String
        /// Window title (legacy) or `AXIdentifier` (hosted); doubles as the identity hint.
        let title: String
        /// Localized `AXDescription` for hosted system extras without a known name.
        let accessibilityDescription: String?
        let frame: CGRect
        let isOffscreen: Bool
        let isSystemImmovable: Bool
        let isControlCenter: Bool
        /// macOS 27+: key in MenuBarAgent's saved positions.
        var agentKey: String? = nil
        var alternateAgentKeys: [String] = []
        var isCoveredByMenus = false
    }

    /// macOS 27+: every item last seen by Accessibility. Items folded into the system « overflow (by a
    /// collapsed spacer or a crowded notch bar) are no longer listed, so they are restored from here.
    private var concealedHostedItems: [String: MenuBarItemSnapshot] = [:]

    private var agentKeyMatcher = AgentKeyMatcher()

    /// An icon's reported frame may reach this far over the edge of the spacer beside it.
    private static let spacerEdgeTolerance: CGFloat = 3

    private var windowOwners = StatusWindowOwners()

    /// Up to macOS 26: windows a collapsed spacer has pushed offscreen, i.e. real icons. macOS stops drawing an icon under
    /// the front app's menus, which would otherwise look the same as a ghost window.
    private var pushedWindows: Set<CGWindowID> = []

    /// macOS 26 (reported as 16.0 to binaries linked against older SDKs) hosts every status item window in
    /// Control Center, so `kCGWindowOwnerPID` no longer names the app that created the item.
    private static let controlCenterHostsAllItems = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 16, minorVersion: 0, patchVersion: 0)
    )

    private static let controlCenterBundleID = "com.apple.controlcenter"

    /// One of BarTidy's gaps in the macOS 27+ menu bar.
    public struct HostedGap: Sendable {
        public let gap: MenuBarGap
        public let agentKey: String
        public let frame: CGRect

        public init(gap: MenuBarGap, agentKey: String, frame: CGRect) {
            self.gap = gap
            self.agentKey = agentKey
            self.frame = frame
        }
    }

    public init() {}

    /// Scan all menu bar status item windows across the current session.
    /// - Parameter hostedEntries: macOS 27+: icons read beforehand. Reading asks every running app, which takes 0.4 s or
    ///   more, so callers that must not block read them off the main thread.
    public func scan(
        geometry: SpacerGeometry,
        language: AppLanguage = .system,
        ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
        ownWindowIDs: Set<CGWindowID> = [],
        hostedMenuBar: Bool = false,
        hostedAnchors: MenuBarAgentLayout.ZoneAnchors? = nil,
        hostedGaps: [HostedGap] = [],
        hostedEntries: [HostedMenuBarReader.Entry]? = nil
    ) -> [MenuBarItemSnapshot] {
        if hostedMenuBar {
            let entries = hostedEntries ?? HostedMenuBarReader.readVisibleEntries(excluding: ownPID)
            return scanHosted(entries: entries, geometry: geometry, language: language, ownPID: ownPID, anchors: hostedAnchors, gaps: hostedGaps)
        }
        // Use .optionAll so we still detect status items pushed offscreen by collapsed spacers,
        // while filtering out inactive/hidden in-screen ghost windows (`!isOnscreen && !isOffscreen`).
        guard let rawList = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        // NSWorkspace.shared.runningApplications can transiently contain duplicate PIDs
        // (especially pid == -1 for terminating/placeholder apps during sleep/wake or relaunch).
        // Filter invalid PIDs and deduplicate safely instead of using uniqueKeysWithValues.
        let runningAppsByPID: [pid_t: NSRunningApplication] = Dictionary(
            NSWorkspace.shared.runningApplications.compactMap { app in
                app.processIdentifier > 0 ? (app.processIdentifier, app) : nil
            },
            uniquingKeysWith: { existing, candidate in
                existing.isTerminated && !candidate.isTerminated ? candidate : existing
            }
        )

        var collected: [RawItem] = []
        let resolvesHostedOwners = Self.controlCenterHostsAllItems && AXIsProcessTrusted()
        var accessibilityItems: [HostedMenuBarReader.Entry]?
        var seenHostedWindows: Set<CGWindowID> = []
        var seenPushedWindows: Set<CGWindowID> = []
        defer {
            if resolvesHostedOwners {
                windowOwners.keepOnly(seenHostedWindows)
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

            // Must sit inside the top menu bar band (y near 0) and have realistic status-icon dimensions.
            if frame.minY > 12 || frame.minY < -12 {
                continue
            }
            if frame.width <= 1 || frame.height <= 1 || frame.height > 64 || frame.width > 500 {
                continue
            }

            let offscreen = SectionClassifier.isOffscreen(frame: frame, screenBounds: geometry.screenBounds)

            // Skip ghost/inactive menu items that claim an on-screen coordinate yet WindowServer marks not onscreen
            // (e.g. disabled Control Center modules like FocusModes / AudioVideoModule, or inactive helper items at x=0).
            let wasPushed = offscreen || pushedWindows.contains(windowNumber)
            if !isOnscreen && !wasPushed {
                continue
            }
            if wasPushed {
                seenPushedWindows.insert(windowNumber)
            }
            let isCovered = !isOnscreen && !offscreen
            // A covered Shown icon has no zone to open, so it is left out.
            if isCovered && SectionClassifier.classify(itemFrame: frame, geometry: geometry) == .shown {
                continue
            }

            var sourcePID = pidNum
            if resolvesHostedOwners, Self.isControlCenter(runningAppsByPID[pidNum], ownerName: ownerName) {
                if accessibilityItems == nil {
                    accessibilityItems = HostedMenuBarReader.readVisibleEntries(excluding: 0)
                }
                seenHostedWindows.insert(windowNumber)
                // Unproven windows are left out rather than filed under Control Center, so rules never act on them.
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

            // A Control Center module switched off while it was hidden is a ghost from then on.
            if isCovered && isControlCenter {
                continue
            }

            let isImmovable = isControlCenter && Self.isImmovableControlCenterItem(title: title)

            collected.append(RawItem(
                windowID: windowNumber,
                pid: sourcePID,
                bundleID: bundleID,
                ownerName: app?.localizedName ?? ownerName,
                title: title,
                accessibilityDescription: nil,
                frame: frame,
                isOffscreen: offscreen || isCovered,
                isSystemImmovable: isImmovable,
                isControlCenter: isControlCenter,
                isCoveredByMenus: isCovered
            ))
        }
        pushedWindows = seenPushedWindows

        return Self.buildSnapshots(from: collected, language: language) { item in
            SectionClassifier.classify(itemFrame: item.frame, geometry: geometry)
        }
    }

    /// Whether a status window belongs to Control Center, by bundle ID or (localized) owner name.
    /// - Parameters:
    ///   - app: Running app owning the window, if known.
    ///   - ownerName: `kCGWindowOwnerName` of the window.
    /// - Returns: True for Control Center.
    private static func isControlCenter(_ app: NSRunningApplication?, ownerName: String) -> Bool {
        app?.bundleIdentifier?.lowercased() == controlCenterBundleID
            || ownerName == "Control Center"
            || ownerName == "控制中心"
    }

    /// macOS 26: proves which app drew a Control Center-hosted status window by matching it against every
    /// app's Accessibility items.
    /// - Parameters:
    ///   - windowID: Status window.
    ///   - frame: Its current frame.
    ///   - items: Accessibility items of all apps, BarTidy included.
    ///   - running: Running apps by PID.
    /// - Returns: The source app's PID, or nil when it cannot be proven.
    private func resolveSourcePID(
        of windowID: CGWindowID,
        frame: CGRect,
        items: [HostedMenuBarReader.Entry],
        running: [pid_t: NSRunningApplication]
    ) -> pid_t? {
        let found = HostedMenuBarReader.indexOfItem(drawnBy: frame, in: items.map(\.frame)).map { items[$0].pid }
        return windowOwners.owner(of: windowID, found: found) { running[$0] != nil }
    }

    /// Resolves an item's current on-screen frame right before it is clicked or dragged.
    /// - Parameter item: Snapshot from an earlier scan.
    /// - Returns: The live frame; for macOS 27+ hosted items nil when the item is no longer visible,
    ///   so callers never act on a stale position.
    public static func resolveLiveFrame(for item: MenuBarItemSnapshot) -> CGRect? {
        guard HostedMenuBarReader.isSynthetic(item.windowID) else {
            return CGSBridge.shared.screenRect(for: item.windowID) ?? item.frame
        }
        let ownerKey = item.identity.ownerKey
        // Only the owner's processes: asking every running app takes up to seconds.
        let pids = NSWorkspace.shared.runningApplications
            .filter { ($0.bundleIdentifier ?? $0.localizedName) == ownerKey || $0.processIdentifier == item.pid }
            .map(\.processIdentifier)
        let entries = HostedMenuBarReader.readVisibleEntries(of: Set(pids))
        let snapshots = buildSnapshots(from: entries.map(Self.rawItem(from:)), language: .system) { _ in .shown }
        return snapshots.first { $0.windowID == item.windowID }?.frame
    }

    /// macOS 27+ scan: visible items come from Accessibility, folded ones from the last scan that saw them.
    /// Zones come from MenuBarAgent's saved positions, which stay valid while an item is folded away.
    /// - Parameters:
    ///   - entries: Result of `HostedMenuBarReader.readVisibleEntries`.
    ///   - geometry: Current spacer geometry, the fallback when no position is saved.
    ///   - language: UI language for friendly names.
    ///   - ownPID: BarTidy's process, excluded from the scan.
    ///   - anchors: BarTidy's spacer keys in the saved positions.
    ///   - gaps: BarTidy's gaps, listed along with the icons.
    /// - Returns: Snapshots ordered right to left.
    private func scanHosted(
        entries: [HostedMenuBarReader.Entry],
        geometry: SpacerGeometry,
        language: AppLanguage,
        ownPID: pid_t,
        anchors: MenuBarAgentLayout.ZoneAnchors?,
        gaps: [HostedGap]
    ) -> [MenuBarItemSnapshot] {
        let positions = MenuBarAgentLayout.readPositions()
        let section: (CGRect, String?) -> MenuBarSection = { frame, key in
            if let anchors, let key, let position = positions[key],
               let section = MenuBarAgentLayout.section(ofPosition: position, positions: positions, anchors: anchors) {
                return section
            }
            return SectionClassifier.classifyHosted(itemFrame: frame, geometry: geometry)
        }
        let raw = assigningAgentKeys(to: entries.map(Self.rawItem(from:)), positions: positions, geometry: geometry, anchors: anchors)
        let visible = Self.buildSnapshots(from: raw, language: language) { section($0.frame, $0.agentKey) }
        let visibleKeys = Set(visible.map(\.id))
        let running = NSWorkspace.shared.runningApplications.map { (pid: $0.processIdentifier, bundleID: $0.bundleIdentifier) }
        let takenPIDs = Set((visible + concealedHostedItems.values).map(\.pid))
        // Collapsed zones fold their items away entirely; Shown items only fold behind a « button, so without
        // one a Shown item that is not visible is really gone.
        let hasOverflow = HostedMenuBarReader.hasOverflow()

        var known: [String: MenuBarItemSnapshot] = [:]
        var folded: [MenuBarItemSnapshot] = []
        for (key, item) in concealedHostedItems where !visibleKeys.contains(key) {
            guard let pid = Self.currentPID(of: item, running: running, takenPIDs: takenPIDs) else {
                // Its app quit. After a relaunch the icon is folded away again and only this copy tells about it.
                known[key] = item
                continue
            }
            let current = section(item.frame, item.menuBarAgentKey)
            if hasOverflow || current != .shown {
                let copy = Self.foldedCopy(of: item, pid: pid, section: current)
                known[key] = copy
                folded.append(copy)
            }
        }
        for item in visible {
            known[item.id] = item
        }
        concealedHostedItems = known

        let all = visible + folded + gaps.map { gap in
            Self.snapshot(of: gap, section: section(gap.frame, gap.agentKey), geometry: geometry, language: language, ownPID: ownPID)
        }
        if all.allSatisfy({ $0.menuBarAgentKey.flatMap { positions[$0] } != nil }) {
            // Instances of one app share a key, hence a position; keep their on-screen order among themselves.
            return all.sorted { lhs, rhs in
                let left = positions[lhs.menuBarAgentKey!]!
                let right = positions[rhs.menuBarAgentKey!]!
                return left != right ? left < right : lhs.frame.maxX > rhs.frame.maxX
            }
        }
        return all.sorted { $0.frame.maxX > $1.frame.maxX }
    }

    private static func snapshot(
        of item: HostedGap, section: MenuBarSection, geometry: SpacerGeometry, language: AppLanguage, ownPID: pid_t
    ) -> MenuBarItemSnapshot {
        let isFolded = (section == .hidden && !geometry.isHiddenExpanded) || (section == .alwaysHidden && !geometry.isAlwaysHiddenExpanded)
        return MenuBarItemSnapshot(
            windowID: HostedMenuBarReader.syntheticWindowID(pid: ownPID, persistenceKey: item.gap.persistenceKey),
            pid: ownPID,
            bundleIdentifier: nil,
            ownerName: "",
            windowTitle: "",
            identity: item.gap.identity,
            frame: item.frame,
            isOffscreen: isFolded,
            isSystemImmovable: false,
            currentSection: section,
            customDisplayName: L10n.text(.gapName, lang: language),
            menuBarAgentKey: item.agentKey
        )
    }

    /// Pairs hosted items with their MenuBarAgent keys.
    /// - Parameters:
    ///   - items: Visible raw items.
    ///   - positions: Result of `MenuBarAgentLayout.readPositions()`.
    ///   - geometry: Current spacer geometry.
    ///   - anchors: BarTidy's spacer keys, which tell keys in different zones apart.
    /// - Returns: The items with their keys set where one exists.
    private func assigningAgentKeys(
        to items: [RawItem], positions: [String: Int], geometry: SpacerGeometry, anchors: MenuBarAgentLayout.ZoneAnchors?
    ) -> [RawItem] {
        var slots = items.enumerated().map { index, item in
            let isSystem = item.bundleID == HostedMenuBarReader.menuBarAgentBundleID
            return (edge: item.frame.maxX, item: Optional(index), icon: isSystem
                ? AgentKeyMatcher.Icon(bundleID: nil, moduleKey: MenuBarAgentLayout.moduleKey(forIdentifier: item.title))
                : AgentKeyMatcher.Icon(bundleID: item.bundleID))
        }
        // A collapsed spacer's frame is stale, but nothing left of it is visible.
        func addSpacer(_ key: String?, frame: CGRect?, isExpanded: Bool) {
            guard let key, let edge = isExpanded ? frame.map({ $0.maxX + Self.spacerEdgeTolerance }) : -.infinity else { return }
            slots.append((edge, nil, .init(bundleID: nil, moduleKey: key)))
        }
        addSpacer(anchors?.hiddenSpacerKey, frame: geometry.hiddenSpacerFrame, isExpanded: geometry.isHiddenExpanded)
        if geometry.isHiddenExpanded {
            addSpacer(anchors?.alwaysHiddenSpacerKey, frame: geometry.alwaysHiddenSpacerFrame, isExpanded: geometry.isAlwaysHiddenExpanded)
        }
        slots.sort { $0.edge > $1.edge }

        let matches = agentKeyMatcher.match(slots.map(\.icon), positions: positions, isOrderReliable: !Self.hasOverlap(items))
        var result = items
        for (slot, match) in zip(slots, matches) {
            guard let index = slot.item else { continue }
            result[index].agentKey = match.key
            result[index].alternateAgentKeys = match.alternates
        }
        return result
    }

    /// After MenuBarAgent restarted, some apps keep reporting where their icon was before the others reconnected,
    /// which puts it on top of another icon.
    private static func hasOverlap(_ items: [RawItem]) -> Bool {
        // The protection indicator always lies on top of an icon while macOS hides it.
        let frames = items.filter { $0.bundleID != ProtectionIndicator.bundleID }.map(\.frame).sorted { $0.midX < $1.midX }
        return zip(frames, frames.dropFirst()).contains { $0.maxX > $1.midX }
    }

    /// Converts an Accessibility entry into the shared raw item form.
    /// - Parameter entry: Visible hosted status item.
    /// - Returns: Raw item without a window ID.
    private static func rawItem(from entry: HostedMenuBarReader.Entry) -> RawItem {
        let isSystem = entry.bundleID == HostedMenuBarReader.menuBarAgentBundleID
        return RawItem(
            windowID: nil,
            pid: entry.pid,
            bundleID: entry.bundleID,
            ownerName: entry.ownerName,
            title: entry.identifier,
            accessibilityDescription: entry.accessibilityDescription,
            frame: entry.frame,
            isOffscreen: false,
            isSystemImmovable: isSystem && hostedImmovableIdentifiers.contains(entry.identifier),
            isControlCenter: isSystem
        )
    }

    /// The process a folded item belongs to now.
    /// - Parameters:
    ///   - item: Snapshot captured while the item was visible.
    ///   - running: The running apps.
    ///   - takenPIDs: Processes that own another item, so a second instance of an app is not taken for its relaunch.
    /// - Returns: The same process, the one that replaced it when the app was relaunched, or nil when the app is not running.
    public static func currentPID(of item: MenuBarItemSnapshot, running: [(pid: pid_t, bundleID: String?)], takenPIDs: Set<pid_t>) -> pid_t? {
        if running.contains(where: { $0.pid == item.pid }) { return item.pid }
        guard let bundleID = item.bundleIdentifier else { return nil }
        return running.first { $0.bundleID == bundleID && !takenPIDs.contains($0.pid) }?.pid
    }

    /// Copies a snapshot that is currently folded into the system overflow, flagged as offscreen.
    /// - Parameters:
    ///   - item: Snapshot captured while the item was visible.
    ///   - pid: The process it belongs to now.
    ///   - section: Its current zone.
    /// - Returns: The same item with `isOffscreen == true`.
    private static func foldedCopy(of item: MenuBarItemSnapshot, pid: pid_t, section: MenuBarSection) -> MenuBarItemSnapshot {
        MenuBarItemSnapshot(
            windowID: pid == item.pid ? item.windowID : HostedMenuBarReader.syntheticWindowID(pid: pid, persistenceKey: item.identity.persistenceKey),
            pid: pid,
            bundleIdentifier: item.bundleIdentifier,
            ownerName: item.ownerName,
            windowTitle: item.windowTitle,
            identity: item.identity,
            frame: item.frame,
            isOffscreen: true,
            isSystemImmovable: item.isSystemImmovable,
            currentSection: section,
            customDisplayName: item.customDisplayName,
            fallbackSymbolName: item.fallbackSymbolName,
            menuBarAgentKey: item.menuBarAgentKey,
            alternateAgentKeys: item.alternateAgentKeys
        )
    }

    /// Assigns stable identities, friendly names and sections to raw items.
    /// - Parameters:
    ///   - collected: Raw items from either scan path.
    ///   - language: UI language for friendly names.
    ///   - section: Section classifier for one item.
    /// - Returns: Snapshots ordered right to left.
    private static func buildSnapshots(
        from collected: [RawItem],
        language: AppLanguage,
        section classify: (RawItem) -> MenuBarSection
    ) -> [MenuBarItemSnapshot] {
        // Count occurrences per display base name so multi-icon / multi-instance apps (e.g. dual QQ, MenubarX) get clear #1/#2 labels.
        var baseNameCounts: [String: Int] = [:]
        for item in collected where !item.isControlCenter {
            baseNameCounts[item.ownerName, default: 0] += 1
        }
        var seenBaseNameIndex: [String: Int] = [:]

        // Group by ownerKey so multi-item apps receive stable deterministic right-to-left indices.
        let grouped = Dictionary(grouping: collected) { item -> String in
            item.bundleID ?? item.ownerName
        }

        var snapshots: [MenuBarItemSnapshot] = []
        for (ownerKey, items) in grouped {
            let ordered = items.sorted { lhs, rhs in
                if lhs.frame.maxX != rhs.frame.maxX {
                    return lhs.frame.maxX > rhs.frame.maxX
                }
                return (lhs.windowID ?? 0) < (rhs.windowID ?? 0)
            }
            // Multi-instance apps can expose the same window title twice; a shared hint would collapse
            // both items onto one persistenceKey, so fall back to the index key for duplicated titles.
            var titleCounts: [String: Int] = [:]
            for item in ordered {
                titleCounts[item.title, default: 0] += 1
            }
            for (idx, item) in ordered.enumerated() {
                let identity = MenuBarItemIdentity(
                    ownerKey: ownerKey,
                    itemIndex: idx,
                    hintTitle: (titleCounts[item.title] ?? 0) > 1 ? nil : item.title
                )
                let section = classify(item)

                var friendlyName: String? = nil
                var symbolName: String? = nil

                if let meta = Self.systemItemMeta(isControlCenter: item.isControlCenter, bundleID: item.bundleID, title: item.title) {
                    friendlyName = L10n.text(meta.key, lang: language)
                    symbolName = meta.symbol
                } else if item.isControlCenter {
                    if let description = item.accessibilityDescription {
                        friendlyName = description.isEmpty ? item.title : description
                        symbolName = Self.genericSystemSymbol
                    } else if !item.title.isEmpty {
                        friendlyName = "\(L10n.text(.sysControlCenter, lang: language)) · \(item.title)"
                        symbolName = Self.genericSystemSymbol
                    } else if item.frame.width >= 100 {
                        friendlyName = L10n.text(.sysClock, lang: language)
                        symbolName = "clock"
                    } else if item.frame.width >= 44 {
                        friendlyName = L10n.text(.sysBattery, lang: language)
                        symbolName = "battery.100"
                    } else {
                        friendlyName = L10n.format(.sysGenericControlItemFormat, lang: language, idx + 1)
                        symbolName = "switch.2"
                    }
                } else if item.bundleID == "com.apple.TextInputMenuAgent" || item.ownerName == "TextInputMenuAgent" {
                    friendlyName = L10n.text(.sysInputMethod, lang: language)
                    symbolName = "keyboard"
                } else if (baseNameCounts[item.ownerName] ?? 0) > 1 {
                    let next = (seenBaseNameIndex[item.ownerName] ?? 0) + 1
                    seenBaseNameIndex[item.ownerName] = next
                    friendlyName = "\(item.ownerName) #\(next)"
                }
                // Titles need Screen Recording, and SystemUIServer's own app icon is blank.
                if symbolName == nil && item.bundleID == Self.systemUIServerBundleID {
                    symbolName = Self.genericSystemSymbol
                }

                snapshots.append(MenuBarItemSnapshot(
                    windowID: item.windowID ?? HostedMenuBarReader.syntheticWindowID(pid: item.pid, persistenceKey: identity.persistenceKey),
                    pid: item.pid,
                    bundleIdentifier: item.bundleID,
                    ownerName: item.ownerName,
                    windowTitle: item.title,
                    identity: identity,
                    frame: item.frame,
                    isOffscreen: item.isOffscreen,
                    isSystemImmovable: item.isSystemImmovable,
                    currentSection: section,
                    customDisplayName: friendlyName,
                    fallbackSymbolName: symbolName,
                    menuBarAgentKey: item.agentKey,
                    alternateAgentKeys: item.alternateAgentKeys,
                    isCoveredByMenus: item.isCoveredByMenus
                ))
            }
        }

        return snapshots.sorted { $0.frame.maxX > $1.frame.maxX }
    }
}
