import AppKit

/// macOS 27+: MenuBarAgent names a saved position after the app's bundle ID only when the app is in `/Applications` or
/// part of macOS. For apps anywhere else, for example in `~/Applications`, it uses the name of their executable.
/// BarTidy works with bundle IDs everywhere, so these names are translated when positions are read and written.
public struct AgentKeyAliases: Equatable, Sendable {
    public struct App: Equatable, Sendable {
        public let bundleID: String
        public let executableName: String
        public let path: String

        public init(bundleID: String, executableName: String, path: String) {
            self.bundleID = bundleID
            self.executableName = executableName
            self.path = path
        }
    }

    private static let bundleIDFolders = ["/Applications/", "/System/"]

    /// Executable name by bundle ID.
    private var names: [String: String]

    public init() {
        names = [:]
    }

    /// Learns about running apps. Those that quit stay known, because their positions stay saved.
    public func updated(with apps: [App]) -> AgentKeyAliases {
        var result = self
        for app in apps {
            let usesBundleID = Self.bundleIDFolders.contains { app.path.hasPrefix($0) }
            result.names[app.bundleID] = usesBundleID ? nil : app.executableName
        }
        return result
    }

    /// Saved positions with bundle IDs in their keys. Entries under the bundle ID of an app that goes by its executable
    /// name are left out: they date from when it was in `/Applications`, and MenuBarAgent ignores them.
    public func reading(_ saved: [String: Int]) -> [String: Int] {
        let bundleIDs = Dictionary(names.map { ($0.value, $0.key) }, uniquingKeysWith: min)
        let used = saved.filter { MenuBarAgentLayout.bundleID(ofStatusKey: $0.key).flatMap { names[$0] } == nil }
        return Dictionary(used.map { (Self.replacingOwner(of: $0.key, using: bundleIDs) ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// Positions with the keys MenuBarAgent looks for.
    public func writing(_ positions: [String: Int]) -> [String: Int] {
        Dictionary(positions.map { (Self.replacingOwner(of: $0.key, using: names) ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// Hands the positions of an app that was moved into or out of `/Applications` over to the name it goes by now.
    /// - Parameters:
    ///   - app: The app, already part of these aliases.
    ///   - item: Autosave name of an icon the app always has; the old positions are used only when it has no new one.
    ///   - saved: Positions as MenuBarAgent saved them.
    /// - Returns: The positions to save, or nil when there is nothing to hand over.
    public func handingOver(_ app: App, item: String, in saved: [String: Int]) -> [String: Int]? {
        let name = names[app.bundleID] ?? app.bundleID
        let oldName = name == app.bundleID ? app.executableName : app.bundleID
        guard saved[MenuBarAgentLayout.statusKey(bundleID: name, autosaveName: item)] == nil,
              saved[MenuBarAgentLayout.statusKey(bundleID: oldName, autosaveName: item)] != nil else {
            return nil
        }
        let kept = saved.filter { MenuBarAgentLayout.bundleID(ofStatusKey: $0.key) != name }
        return Dictionary(kept.map { (Self.replacingOwner(of: $0.key, using: [oldName: name]) ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// Keys remembered from before their app was known, with bundle IDs.
    public func reading(_ keys: Set<String>) -> Set<String> {
        keys.union(reading(Dictionary(uniqueKeysWithValues: keys.map { ($0, 0) })).keys)
    }

    private static func replacingOwner(of key: String, using owners: [String: String]) -> String? {
        guard let owner = MenuBarAgentLayout.bundleID(ofStatusKey: key), let replacement = owners[owner] else { return nil }
        let prefix = MenuBarAgentLayout.statusKey(bundleID: owner, autosaveName: "")
        return MenuBarAgentLayout.statusKey(bundleID: replacement, autosaveName: String(key.dropFirst(prefix.count)))
    }
}

extension AgentKeyAliases {
    private static let lock = NSLock()
    private static var known = AgentKeyAliases()
    /// 应用列表变化后才重新查。每个应用的信息都要跨进程查询，一百多个应用约需 25 毫秒，而这里调用得很频繁。
    /// 列表每变一次加一；`known` 对应的是 `knownVersion` 那时的列表。
    private static var version = 0
    private static var knownVersion = -1
    private static let observation = NSWorkspace.shared.observe(\.runningApplications) { _, _ in setOutdated() }

    /// Names of the apps that ran since BarTidy started.
    public static func current() -> AgentKeyAliases {
        _ = observation
        let (latest, cached) = lock.withLock { (version, knownVersion == version ? known : nil) }
        if let cached { return cached }
        // 查询时不能占着锁：系统可能在这期间通知列表变化。
        // BarTidy 自己排最后：别处可能还有一份同标识的在运行，不能让它盖掉自己的名称，否则认不出自己的间隔器。
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }.compactMap(App.init)
            + [App.current].compactMap { $0 }
        return lock.withLock {
            known = known.updated(with: apps)
            knownVersion = latest
            return known
        }
    }

    /// 让下次 `current()` 重新查。应用启动后才变成菜单栏应用时，系统不通知，要定时调用。
    public static func setOutdated() {
        lock.withLock { version += 1 }
    }
}

extension AgentKeyAliases.App {
    /// BarTidy itself.
    public static let current = AgentKeyAliases.App(.current)

    init?(_ app: NSRunningApplication) {
        guard let bundleID = app.bundleIdentifier, let executable = app.executableURL, let path = app.bundleURL?.path else { return nil }
        self.init(bundleID: bundleID, executableName: executable.lastPathComponent, path: path)
    }
}
