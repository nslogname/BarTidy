import Foundation

/// Semantic version parsed from strings such as `"v0.1.1"`, `"0.2.0"`, or `"1.0.0-beta.1"`.
public struct SemVer: Comparable, Equatable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    /// Optional fourth component (e.g. `0.2.4.1`), used by hotfix releases.
    public let revision: Int
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int, revision: Int = 0, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.revision = revision
        if let prerelease, !prerelease.isEmpty {
            self.prerelease = prerelease
        } else {
            self.prerelease = nil
        }
    }

    public init?(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        // Strip optional build metadata (+...)
        if let plusIdx = s.firstIndex(of: "+") {
            s = String(s[..<plusIdx])
        }
        let prePart: String?
        let corePart: String
        if let dashIdx = s.firstIndex(of: "-") {
            corePart = String(s[..<dashIdx])
            prePart = String(s[s.index(after: dashIdx)...])
        } else {
            corePart = s
            prePart = nil
        }

        let parts = corePart.split(separator: ".").map(String.init)
        guard !parts.isEmpty, parts.count <= 4 else { return nil }
        guard let major = Int(parts[0]), major >= 0 else { return nil }
        let minor = parts.count > 1 ? Int(parts[1]) : 0
        let patch = parts.count > 2 ? Int(parts[2]) : 0
        let revision = parts.count > 3 ? Int(parts[3]) : 0
        guard let minor, minor >= 0, let patch, patch >= 0, let revision, revision >= 0 else { return nil }

        self.init(major: major, minor: minor, patch: patch, revision: revision, prerelease: prePart)
    }

    public var description: String {
        let base = revision > 0 ? "\(major).\(minor).\(patch).\(revision)" : "\(major).\(minor).\(patch)"
        if let prerelease {
            return "\(base)-\(prerelease)"
        }
        return base
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        if lhs.revision != rhs.revision { return lhs.revision < rhs.revision }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (_?, nil):
            // Pre-release has lower precedence than the corresponding stable release.
            return true
        case (nil, _?):
            return false
        case let (l?, r?):
            return l.compare(r, options: .numeric) == .orderedAscending
        }
    }
}

/// Parsed metadata for the latest GitHub Release of BarTidy.
public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: SemVer
    public let releaseURL: URL
    public let dmgDownloadURL: URL?
    public let releaseNotes: String
    public let publishedAt: String?

    public init(
        tagName: String,
        version: SemVer,
        releaseURL: URL,
        dmgDownloadURL: URL?,
        releaseNotes: String,
        publishedAt: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.releaseURL = releaseURL
        self.dmgDownloadURL = dmgDownloadURL
        self.releaseNotes = releaseNotes
        self.publishedAt = publishedAt
    }
}

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(current: SemVer, latest: SemVer)
    case updateAvailable(current: SemVer, release: ReleaseInfo)
    case failed(String)
}

/// Pure-Swift, zero-dependency update checker backed by the GitHub Releases API.
public struct UpdateChecker: Sendable {
    public static let defaultRepoOwner = "nslogname"
    public static let defaultRepoName = "BarTidy"
    public static let homebrewUpgradeCommand = "brew upgrade --cask bartidy"

    public let owner: String
    public let repo: String

    public init(owner: String = defaultRepoOwner, repo: String = defaultRepoName) {
        self.owner = owner
        self.repo = repo
    }

    public var latestReleaseAPIURL: URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
    }

    public var releasesPageURL: URL {
        URL(string: "https://github.com/\(owner)/\(repo)/releases")!
    }

    /// Marketing version from the running bundle's `CFBundleShortVersionString` (e.g. `0.2.7`).
    /// Falls back to `0.1.0` only when the bundle carries no version at all.
    public static var currentAppVersion: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return v
        }
        return "0.1.0"
    }

    /// Build number from the running bundle's `CFBundleVersion` (e.g. `24`).
    public static var currentAppBuildNumber: String {
        if let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
            let trimmed = b.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return "1"
    }

    /// Combines the marketing version and build number into a UI display string (e.g. `0.2.7 (24)`).
    /// The build part is omitted when the build number is empty or merely repeats inside the version.
    public static func displayVersion(shortVersion: String, buildNumber: String) -> String {
        let v = shortVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = buildNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return b }
        if b.isEmpty || v.hasSuffix("(\(b))") { return v }
        return "\(v) (\(b))"
    }

    /// Version string every UI surface should present, sourced from the running bundle's Info.plist.
    public static var currentAppVersionDisplay: String {
        displayVersion(shortVersion: currentAppVersion, buildNumber: currentAppBuildNumber)
    }

    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let html_url: String
        let body: String?
        let published_at: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]?
    }

    public enum ParseError: Error, LocalizedError {
        case invalidVersion(String)
        case invalidURL(String)

        public var errorDescription: String? {
            switch self {
            case .invalidVersion(let raw):
                return "Invalid release version tag: \(raw)"
            case .invalidURL(let raw):
                return "Invalid release URL: \(raw)"
            }
        }
    }

    /// Parses raw GitHub `/releases/latest` JSON into a strongly-typed `ReleaseInfo`.
    public static func parseRelease(data: Data) throws -> ReleaseInfo {
        let payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        guard let semVer = SemVer(payload.tag_name) else {
            throw ParseError.invalidVersion(payload.tag_name)
        }
        guard let releaseURL = URL(string: payload.html_url) else {
            throw ParseError.invalidURL(payload.html_url)
        }
        let dmgURL: URL? = payload.assets?
            .first(where: { $0.name.lowercased().hasSuffix(".dmg") })
            .flatMap { URL(string: $0.browser_download_url) }

        return ReleaseInfo(
            tagName: payload.tag_name,
            version: semVer,
            releaseURL: releaseURL,
            dmgDownloadURL: dmgURL,
            releaseNotes: (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            publishedAt: payload.published_at
        )
    }

    /// Compares a local version string against a remote `ReleaseInfo`.
    public static func evaluate(currentVersion: String, release: ReleaseInfo) -> UpdateCheckResult {
        guard let current = SemVer(currentVersion) else {
            return .failed("Invalid local version: \(currentVersion)")
        }
        if release.version > current {
            return .updateAvailable(current: current, release: release)
        }
        return .upToDate(current: current, latest: release.version)
    }

    /// Queries GitHub Releases API for the latest stable version.
    public func checkLatest(currentVersion: String = UpdateChecker.currentAppVersion) async -> UpdateCheckResult {
        var request = URLRequest(url: latestReleaseAPIURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("BarTidy/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failed("Unexpected network response")
            }
            guard (200...299).contains(http.statusCode) else {
                return .failed("HTTP \(http.statusCode)")
            }
            let release = try Self.parseRelease(data: data)
            return Self.evaluate(currentVersion: currentVersion, release: release)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
