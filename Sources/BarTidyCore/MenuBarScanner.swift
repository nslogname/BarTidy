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

    public init() {}

    /// Scan all menu bar status item windows across the current session.
    public func scan(
        geometry: SpacerGeometry,
        language: AppLanguage = .system,
        ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
        ownWindowIDs: Set<CGWindowID> = []
    ) -> [MenuBarItemSnapshot] {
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

        struct RawItem {
            let windowID: CGWindowID
            let pid: pid_t
            let bundleID: String?
            let ownerName: String
            let title: String
            let frame: CGRect
            let isOffscreen: Bool
            let isSystemImmovable: Bool
            let isControlCenter: Bool
        }

        var collected: [RawItem] = []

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
            if !isOnscreen && !offscreen {
                continue
            }

            let app = runningAppsByPID[pidNum]
            let bundleID = app?.bundleIdentifier
            let isControlCenter = (bundleID?.lowercased() == "com.apple.controlcenter")
                || ownerName == "Control Center"
                || ownerName == "控制中心"

            let isImmovable = isControlCenter && Self.immovableControlCenterTitles.contains(title)

            collected.append(RawItem(
                windowID: windowNumber,
                pid: pidNum,
                bundleID: bundleID,
                ownerName: app?.localizedName ?? ownerName,
                title: title,
                frame: frame,
                isOffscreen: offscreen,
                isSystemImmovable: isImmovable,
                isControlCenter: isControlCenter
            ))
        }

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
                return lhs.windowID < rhs.windowID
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
                let section = SectionClassifier.classify(itemFrame: item.frame, geometry: geometry)

                var friendlyName: String? = nil
                var symbolName: String? = nil

                if item.isControlCenter {
                    if let meta = Self.controlCenterMeta[item.title] {
                        friendlyName = L10n.text(meta.key, lang: language)
                        symbolName = meta.symbol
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
                    windowID: item.windowID,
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
                    fallbackSymbolName: symbolName
                ))
            }
        }

        return snapshots.sorted { $0.frame.maxX > $1.frame.maxX }
    }
}
