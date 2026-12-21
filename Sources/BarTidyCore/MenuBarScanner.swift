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

    /// Control Center / system items that macOS refuses to move via Cmd+Drag.
    private static let immovableControlCenterTitles: Set<String> = [
        "Clock",
        "BentoBox",
        "Siri",
        "NotificationCenter"
    ]

    /// Localized keys and SF Symbols for macOS Control Center sub-items.
    private static let controlCenterMeta: [String: (key: L10nKey, symbol: String)] = [
        "Clock": (.sysClock, "clock"),
        "BentoBox": (.sysControlCenter, "switch.2"),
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
        "Hearing": (.sysHearing, "ear")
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

    private static let genericSystemSymbol = "switch.2"

    /// Raw status item gathered from either CGWindowList (macOS 14-26) or Accessibility (macOS 27+).
    struct RawItem {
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
    }

    /// macOS 27+: every item last seen by Accessibility. Items folded into the system « overflow (by a
    /// collapsed spacer or a crowded notch bar) are no longer listed, so they are restored from here.
    private var concealedHostedItems: [String: MenuBarItemSnapshot] = [:]

    /// macOS 26: last proven source app of each Control Center-hosted status window, used only while
    /// Accessibility momentarily fails to report the item (e.g. a busy app hitting the messaging timeout).
    private var sourcePIDsByWindow: [CGWindowID: pid_t] = [:]

    /// macOS 26 (reported as 16.0 to binaries linked against older SDKs) hosts every status item window in
    /// Control Center, so `kCGWindowOwnerPID` no longer names the app that created the item.
    private static let controlCenterHostsAllItems = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 16, minorVersion: 0, patchVersion: 0)
    )

    private static let controlCenterBundleID = "com.apple.controlcenter"

    public init() {}

    /// Scan all menu bar status item windows across the current session.
    public func scan(
        geometry: SpacerGeometry,
        language: AppLanguage = .system,
        ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
        ownWindowIDs: Set<CGWindowID> = [],
        hostedMenuBar: Bool = false,
        hostedAnchors: MenuBarAgentLayout.ZoneAnchors? = nil,
        hostedEntries: [HostedMenuBarReader.Entry]? = nil
    ) -> [MenuBarItemSnapshot] {
        if hostedMenuBar {
            return scanHosted(geometry: geometry, language: language, ownPID: ownPID, anchors: hostedAnchors, entries: hostedEntries)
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
        defer {
            if resolvesHostedOwners {
                sourcePIDsByWindow = sourcePIDsByWindow.filter { seenHostedWindows.contains($0.key) }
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

            // Must sit in some attached display's menu bar band and have realistic status-icon dimensions.
            let screens = DisplayGeometry.currentScreenBoundsCG()
            if !screens.isEmpty {
                if !DisplayGeometry.isInAnyMenuBarBand(frame, screens: screens) {
                    continue
                }
            } else if frame.minY > 12 || frame.minY < -12 {
                continue
            }
            if frame.width <= 1 || frame.height <= 1 || frame.height > 64 || frame.width > 500 {
                continue
            }

            let offscreen = screens.isEmpty
                ? SectionClassifier.isOffscreen(frame: frame, screenBounds: geometry.screenBounds)
                : DisplayGeometry.isOffscreenOnAllScreens(frame, screens: screens)

            // Skip ghost/inactive menu items that claim an on-screen coordinate yet WindowServer marks not onscreen
            // (e.g. disabled Control Center modules like FocusModes / AudioVideoModule, or inactive helper items at x=0).
            if !isOnscreen && !offscreen {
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

            let isImmovable = isControlCenter && Self.immovableControlCenterTitles.contains(title)

            collected.append(RawItem(
                windowID: windowNumber,
                pid: sourcePID,
                bundleID: bundleID,
                ownerName: app?.localizedName ?? ownerName,
                title: title,
                accessibilityDescription: nil,
                frame: frame,
                isOffscreen: offscreen,
                isSystemImmovable: isImmovable,
                isControlCenter: isControlCenter
            ))
        }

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
    /// app's Accessibility items, falling back to the last proof while the app is still running.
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
        if let index = HostedMenuBarReader.indexOfItem(drawnBy: frame, in: items.map(\.frame)) {
            sourcePIDsByWindow[windowID] = items[index].pid
            return items[index].pid
        }
        guard let cached = sourcePIDsByWindow[windowID], running[cached] != nil else {
            return nil
        }
        return cached
    }

    /// Resolves an item's current on-screen frame right before it is clicked or dragged.
    /// - Parameter item: Snapshot from an earlier scan.
    /// - Returns: The live frame; for macOS 27+ hosted items nil when the item is no longer visible,
    ///   so callers never act on a stale position.
    public static func resolveLiveFrame(for item: MenuBarItemSnapshot) -> CGRect? {
        resolveLiveFrame(for: item, onScreen: nil)
    }

    /// Resolves the replica of `item` on `screenBounds` when a trigger display is known.
    /// Hosted items are drawn once per display, so a secondary-screen click must not reuse the main-screen frame.
    public static func resolveLiveFrame(for item: MenuBarItemSnapshot, onScreen screenBounds: CGRect?) -> CGRect? {
        guard HostedMenuBarReader.isSynthetic(item.windowID) else {
            let frame = CGSBridge.shared.screenRect(for: item.windowID) ?? item.frame
            if let screenBounds, SectionClassifier.isOffscreen(frame: frame, onScreen: screenBounds) {
                return nil
            }
            return frame
        }
        if let screenBounds {
            let slots = HostedMenuBarReader.readHostedSlots()
            let replicas = HostedMenuBarReader.frames(
                forPID: item.pid,
                itemIndex: item.processItemIndex,
                slots: slots
            )
            if let match = replicas.first(where: { DisplayGeometry.itemBelongs(to: screenBounds, item: $0.frame) || DisplayGeometry.isInMenuBarBand($0.frame, screenCG: screenBounds) }) {
                return match.frame
            }
        }
        let ownerKey = item.identity.ownerKey
        let entries = preferredBarEntries(
            HostedMenuBarReader.readVisibleEntries(excluding: ProcessInfo.processInfo.processIdentifier)
                .filter { ($0.bundleID ?? $0.ownerName) == ownerKey }
        )
        let snapshots = buildSnapshots(from: entries.map(Self.rawItem(from:)), language: .system) { _ in .shown }
        if let screenBounds {
            return snapshots.first {
                $0.pid == item.pid && $0.processItemIndex == item.processItemIndex
                    && !SectionClassifier.isOffscreen(frame: $0.frame, onScreen: screenBounds)
            }?.frame
        }
        return snapshots.first { $0.windowID == item.windowID }?.frame
    }

    /// macOS 27+ scan: visible items come from Accessibility, folded ones from the last scan that saw them.
    /// Zones come from MenuBarAgent's saved positions, which stay valid while an item is folded away.
    /// - Parameters:
    ///   - geometry: Current spacer geometry, the fallback when no position is saved.
    ///   - language: UI language for friendly names.
    ///   - ownPID: BarTidy's process, excluded from the scan.
    ///   - anchors: BarTidy's spacer keys in the saved positions.
    /// - Returns: Snapshots ordered right to left.
    private func scanHosted(
        geometry: SpacerGeometry,
        language: AppLanguage,
        ownPID: pid_t,
        anchors: MenuBarAgentLayout.ZoneAnchors?,
        entries: [HostedMenuBarReader.Entry]?
    ) -> [MenuBarItemSnapshot] {
        let positions = MenuBarAgentLayout.readPositions()
        let section: (CGRect, String?) -> MenuBarSection = { frame, key in
            if let anchors, let key, let position = positions[key],
               let section = MenuBarAgentLayout.section(ofPosition: position, positions: positions, anchors: anchors) {
                return section
            }
            return SectionClassifier.classifyHosted(itemFrame: frame, geometry: geometry)
        }
        let raw = Self.assigningAgentKeys(
            to: Self.preferredBarEntries(entries ?? HostedMenuBarReader.readVisibleEntries(excluding: ownPID)).map(Self.rawItem(from:)),
            positions: positions
        )
        let runningPIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        let prior = concealedHostedItems.values.filter { runningPIDs.contains($0.pid) }
        let visible = Self.buildSnapshots(from: raw, known: prior, language: language) { section($0.frame, $0.agentKey) }
        let visibleKeys = Set(visible.map(\.id))
        // Collapsed zones fold their items away entirely; Shown items only fold behind a « button, so without
        // one a Shown item that is not visible is really gone.
        let hasOverflow = HostedMenuBarReader.hasOverflow()

        var known: [String: MenuBarItemSnapshot] = [:]
        for (key, item) in concealedHostedItems where !visibleKeys.contains(key) && runningPIDs.contains(item.pid) {
            let current = section(item.frame, item.menuBarAgentKey)
            if hasOverflow || current != .shown {
                known[key] = Self.foldedCopy(of: item, section: current)
            }
        }
        let folded = Array(known.values)
        for item in visible {
            known[item.id] = item
        }
        concealedHostedItems = known

        let all = visible + folded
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

    /// Pairs hosted items with their MenuBarAgent keys. An app's items and its saved keys are both matched
    /// right to left, because folding into the « overflow always removes an app's leftmost items first.
    /// - Parameters:
    ///   - items: Visible raw items.
    ///   - positions: Result of `MenuBarAgentLayout.readPositions()`.
    /// - Returns: The items with `agentKey` set where a key exists.
    private static func assigningAgentKeys(to items: [RawItem], positions: [String: Int]) -> [RawItem] {
        var keysByOwner: [String: [String]] = [:]
        var nextIndexByOwner: [String: Int] = [:]
        var claimed = Set<String>()
        let rightToLeft = items.indices.sorted { items[$0].frame.maxX > items[$1].frame.maxX }
        var result = items
        for index in rightToLeft {
            let item = items[index]
            if item.bundleID == HostedMenuBarReader.menuBarAgentBundleID {
                result[index].agentKey = MenuBarAgentLayout.moduleKey(forIdentifier: item.title)
                continue
            }
            let ownerToken = item.bundleID ?? item.ownerName
            let keys: [String]
            if let cached = keysByOwner[ownerToken] {
                keys = cached
            } else {
                let bundleKeys = item.bundleID.map { MenuBarAgentLayout.statusKeys(forBundleID: $0, in: positions) } ?? []
                if bundleKeys.isEmpty {
                    keys = MenuBarAgentLayout.statusKeys(
                        matching: MenuBarAgentLayout.identityAliases(bundleID: item.bundleID, ownerName: item.ownerName),
                        in: positions,
                        excluding: claimed
                    )
                } else {
                    keys = bundleKeys
                }
                keysByOwner[ownerToken] = keys
            }
            let next = nextIndexByOwner[ownerToken] ?? 0
            nextIndexByOwner[ownerToken] = next + 1
            // Instances of the same app share their autosave names, hence their keys.
            if !keys.isEmpty {
                let key = keys[min(next, keys.count - 1)]
                result[index].agentKey = key
                claimed.insert(key)
            }
        }
        return result
    }

    /// Hosted extras are drawn once per display. Identity is assigned from one bar so a replica
    /// on another screen is not treated as a second WeChat or a second copy of the same app.
    static func preferredBarEntries(_ entries: [HostedMenuBarReader.Entry], screens: [CGRect]? = nil) -> [HostedMenuBarReader.Entry] {
        let screens = screens ?? DisplayGeometry.currentScreenBoundsCG()
        guard screens.count > 1 else { return entries }
        let grouped = Dictionary(grouping: entries) { entry -> String in
            if let screen = DisplayGeometry.screenContaining(entry.frame, screens: screens) {
                return "\(screen.minX),\(screen.minY),\(screen.width)"
            }
            return "unknown"
        }
        if let primary = screens.first {
            let key = "\(primary.minX),\(primary.minY),\(primary.width)"
            if let preferred = grouped[key], !preferred.isEmpty {
                // An app whose extras bar is currently anchored to another display has no copy in the
                // preferred group. Keeping one entry for such owners stops the scan from silently losing
                // an item; owners already present stay deduplicated to their preferred-bar replicas.
                return Self.completingWithAbsentOwners(preferred, entries: entries)
            }
        }
        let majority = grouped.max(by: { $0.value.count < $1.value.count })?.value ?? entries
        return Self.completingWithAbsentOwners(majority, entries: entries)
    }

    /// Pairs one bar's deduplicated entries with the single entry of every owner that bar does not list.
    private static func completingWithAbsentOwners(
        _ base: [HostedMenuBarReader.Entry],
        entries: [HostedMenuBarReader.Entry]
    ) -> [HostedMenuBarReader.Entry] {
        let baseOwners = Set(base.map { $0.bundleID ?? $0.ownerName })
        let extras = entries.filter { !baseOwners.contains($0.bundleID ?? $0.ownerName) }
        return extras.isEmpty ? base : base + extras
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

    /// Copies a snapshot that is currently folded into the system overflow, flagged as offscreen.
    /// - Parameters:
    ///   - item: Snapshot captured while the item was visible.
    ///   - section: Its current zone.
    /// - Returns: The same item with `isOffscreen == true`.
    private static func foldedCopy(of item: MenuBarItemSnapshot, section: MenuBarSection) -> MenuBarItemSnapshot {
        MenuBarItemSnapshot(
            windowID: item.windowID,
            pid: item.pid,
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
            processItemIndex: item.processItemIndex,
            menuBarAgentKey: item.menuBarAgentKey
        )
    }

    /// Assigns stable identities, friendly names and sections to raw items.
    /// - Parameters:
    ///   - collected: Raw items from either scan path.
    ///   - language: UI language for friendly names.
    ///   - section: Section classifier for one item.
    /// - Returns: Snapshots ordered right to left.
    static func buildSnapshots(
        from collected: [RawItem],
        known: [MenuBarItemSnapshot] = [],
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
        // Duplicate display names such as two WeChat apps must keep the same #1/#2 labels
        // across scans, so number them by bundle identity rather than dictionary order.
        for ownerKey in grouped.keys.sorted() {
            let items = grouped[ownerKey] ?? []
            let previous = known.filter { $0.identity.ownerKey == ownerKey }
            let multipleProcesses = Set(items.map(\.pid) + previous.map(\.pid)).count > 1
                || previous.contains { $0.identity.isProcessScoped || $0.processItemIndex != $0.identity.itemIndex }
            var used = Set(previous.map { $0.identity.itemIndex })
            var processCounts: [pid_t: Int] = [:]
            let ordered = items.sorted { lhs, rhs in
                if lhs.pid != rhs.pid { return lhs.pid < rhs.pid }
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
            for (offset, item) in ordered.enumerated() {
                let local = processCounts[item.pid, default: 0]
                processCounts[item.pid] = local + 1
                var idx = offset
                var hint = (titleCounts[item.title] ?? 0) > 1 ? nil : item.title
                if multipleProcesses {
                    if let prior = previous.first(where: { $0.pid == item.pid && $0.processItemIndex == local }) {
                        idx = prior.identity.itemIndex
                        hint = prior.identity.hintTitle
                    } else {
                        idx = 0
                        while used.contains(idx) { idx += 1 }
                        used.insert(idx)
                        // Never reassign a sibling's old owner-wide index on a cold scan.
                        let launch = NSRunningApplication(processIdentifier: item.pid)?.launchDate?.timeIntervalSince1970 ?? 0
                        hint = "instance:\(item.pid):\(Int64(launch * 1000)):\(local)"
                    }
                }
                let identity = MenuBarItemIdentity(
                    ownerKey: ownerKey,
                    itemIndex: idx,
                    hintTitle: hint
                )
                let section = classify(item)

                var friendlyName: String? = nil
                var symbolName: String? = nil

                if item.isControlCenter {
                    if let meta = Self.controlCenterMeta[item.title] ?? Self.hostedSystemMeta[item.title] {
                        friendlyName = L10n.text(meta.key, lang: language)
                        symbolName = meta.symbol
                    } else if let description = item.accessibilityDescription {
                        friendlyName = description.isEmpty ? item.title : description
                        symbolName = Self.genericSystemSymbol
                    } else if !item.title.isEmpty {
                        friendlyName = "\(L10n.text(.sysControlCenter, lang: language)) · \(item.title)"
                        symbolName = "switch.2"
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
                    processItemIndex: local,
                    menuBarAgentKey: item.agentKey
                ))
            }
        }

        return snapshots.sorted { $0.frame.maxX > $1.frame.maxX }
    }
}
