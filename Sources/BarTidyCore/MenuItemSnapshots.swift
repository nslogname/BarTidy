import CoreGraphics
import Foundation

/// 扫描到的一个图标，还没有身份和名称。
struct RawMenuItem {
    /// 图标的窗口；macOS 27 上图标没有自己的窗口，为 nil。
    let windowID: CGWindowID?
    let pid: pid_t
    let bundleID: String?
    let ownerName: String
    /// 窗口标题或 `AXIdentifier`，也用来识别身份。
    let title: String
    /// 系统图标的本地化 `AXDescription`，不认识它时用来显示。
    var accessibilityDescription: String?
    let frame: CGRect
    let isOffscreen: Bool
    let isSystemImmovable: Bool
    let isControlCenter: Bool
    /// macOS 27：在 MenuBarAgent 保存的位置里用的键。
    var agentKey: String?
    var alternateAgentKeys: [String] = []
    var isCoveredByMenus = false
}

/// 给扫描结果配上稳定的身份、名称和分区。两种菜单栏都用它，保证升级系统后规则仍然对得上。
public enum MenuItemSnapshots {
    /// 最高位为 1，不会和真实窗口编号重复。
    private static let syntheticIDFlag: UInt32 = 0x8000_0000
    /// FNV-1a 32 位哈希的初值和质数。
    private static let fnvOffsetBasis: UInt32 = 0x811C_9DC5
    private static let fnvPrime: UInt32 = 0x0100_0193

    /// 没有窗口的图标用的编号，同一个图标每次扫描都相同。
    public static func syntheticWindowID(pid: pid_t, persistenceKey: String) -> CGWindowID {
        var hash = fnvOffsetBasis
        for byte in "\(pid)|\(persistenceKey)".utf8 {
            hash = (hash ^ UInt32(byte)) &* fnvPrime
        }
        return syntheticIDFlag | (hash & ~syntheticIDFlag)
    }

    /// - Parameter classify: 判断图标所在的分区。
    /// - Returns: 从右到左排列的快照。
    static func build(
        from collected: [RawMenuItem], language: AppLanguage, section classify: (RawMenuItem) -> MenuBarSection
    ) -> [MenuBarItemSnapshot] {
        // 同名的多个图标（如双开的 QQ）要标上 #1、#2。
        var baseNameCounts: [String: Int] = [:]
        for item in collected where !item.isControlCenter {
            baseNameCounts[item.ownerName, default: 0] += 1
        }
        var seenBaseNameIndex: [String: Int] = [:]

        // 按应用分组，组内从右到左编号。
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
            // 标题重复时不能拿来当标识，否则两个图标会共用一个 persistenceKey，改用序号。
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

                if let meta = SystemMenuItems.meta(isControlCenter: item.isControlCenter, bundleID: item.bundleID, title: item.title) {
                    friendlyName = L10n.text(meta.key, lang: language)
                    symbolName = meta.symbol
                } else if item.isControlCenter {
                    if let description = item.accessibilityDescription {
                        friendlyName = description.isEmpty ? item.title : description
                        symbolName = SystemMenuItems.genericSymbol
                    } else if !item.title.isEmpty {
                        friendlyName = "\(L10n.text(.sysControlCenter, lang: language)) · \(item.title)"
                        symbolName = SystemMenuItems.genericSymbol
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
                // 读标题需要屏幕录制权限，而 SystemUIServer 自己的应用图标是空白的。
                if symbolName == nil && item.bundleID == SystemMenuItems.systemUIServerBundleID {
                    symbolName = SystemMenuItems.genericSymbol
                }

                snapshots.append(MenuBarItemSnapshot(
                    windowID: item.windowID ?? syntheticWindowID(pid: item.pid, persistenceKey: identity.persistenceKey),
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
