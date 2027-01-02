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

/// Parsed metadata for a GitHub Release of BarTidy.
public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: SemVer
    public let releaseURL: URL
    public let dmgDownloadURL: URL?
    /// Signed description of the DMG that Sparkle installs from; releases before 1.0.0 have none.
    public let appcastURL: URL?
    public let releaseNotes: String
    public let publishedAt: String?

    public init(
        tagName: String,
        version: SemVer,
        releaseURL: URL,
        dmgDownloadURL: URL?,
        appcastURL: URL? = nil,
        releaseNotes: String,
        publishedAt: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.releaseURL = releaseURL
        self.dmgDownloadURL = dmgDownloadURL
        self.appcastURL = appcastURL
        self.releaseNotes = releaseNotes
        self.publishedAt = publishedAt
    }
}

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(current: SemVer)
    case updateAvailable(current: SemVer, release: ReleaseInfo)
    case failed(String)

    public var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}

/// Update checker backed by the GitHub Releases API. It picks the release; `UpdateInstaller` installs it.
public struct UpdateChecker: Sendable {
    public static let defaultRepoOwner = "nslogname"
    public static let defaultRepoName = "BarTidy"
    private static let appcastAssetName = "appcast.xml"
    public static let homebrewUpgradeCommand = "brew upgrade --cask bartidy"

    public let owner: String
    public let repo: String

    public init(owner: String = defaultRepoOwner, repo: String = defaultRepoName) {
        self.owner = owner
        self.repo = repo
    }

    /// Lists releases instead of asking for `releases/latest`, which knows nothing about the caller's macOS.
    public var releasesAPIURL: URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=100")!
    }

    public var repositoryURL: URL {
        URL(string: "https://github.com/\(owner)/\(repo)")!
    }

    public var issuesURL: URL {
        repositoryURL.appending(path: "issues")
    }

    public var releasesPageURL: URL {
        URL(string: "https://github.com/\(owner)/\(repo)/releases/latest")!
    }

    public static var currentAppVersion: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return v
        }
        return "0.1.0"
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
        case noCompatibleRelease(osMajor: Int)

        public var errorDescription: String? {
            switch self {
            case .noCompatibleRelease(let osMajor):
                return "No release found for macOS \(osMajor)"
            }
        }
    }

    /// Parses raw GitHub `/releases` JSON, skipping drafts, prereleases and tags that are not versions.
    public static func parseReleases(data: Data) throws -> [ReleaseInfo] {
        try JSONDecoder().decode([GitHubReleasePayload].self, from: data).compactMap { payload in
            guard payload.draft != true, payload.prerelease != true,
                  let version = SemVer(payload.tag_name),
                  let releaseURL = URL(string: payload.html_url) else {
                return nil
            }
            let dmgURL: URL? = payload.assets?
                .first(where: { $0.name.lowercased().hasSuffix(".dmg") })
                .flatMap { URL(string: $0.browser_download_url) }
            let appcastURL: URL? = payload.assets?
                .first(where: { $0.name == appcastAssetName })
                .flatMap { URL(string: $0.browser_download_url) }

            return ReleaseInfo(
                tagName: payload.tag_name,
                version: version,
                releaseURL: releaseURL,
                dmgDownloadURL: dmgURL,
                appcastURL: appcastURL,
                releaseNotes: (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                publishedAt: payload.published_at
            )
        }
    }

    /// Newest release line a macOS version may install: 1.x serves macOS 14-26, 2.x requires macOS 27.
    /// Later lines stay hidden until a release that knows their requirements raises this limit.
    public static func maxReleaseMajor(osMajor: Int) -> Int {
        osMajor >= 27 ? 2 : 1
    }

    /// Picks the highest version that runs on the given macOS, whatever order GitHub lists releases in.
    public static func latestCompatible(in releases: [ReleaseInfo], osMajor: Int) -> ReleaseInfo? {
        releases
            .filter { $0.version.major <= maxReleaseMajor(osMajor: osMajor) }
            .max { $0.version < $1.version }
    }

    /// Compares a local version string against a remote `ReleaseInfo`.
    public static func evaluate(currentVersion: String, release: ReleaseInfo) -> UpdateCheckResult {
        guard let current = SemVer(currentVersion) else {
            return .failed("Invalid local version: \(currentVersion)")
        }
        if release.version > current {
            return .updateAvailable(current: current, release: release)
        }
        return .upToDate(current: current)
    }

    /// Queries GitHub Releases API for the latest stable version that runs on this macOS.
    public func checkLatest(
        currentVersion: String = UpdateChecker.currentAppVersion,
        osMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) async -> UpdateCheckResult {
        var request = URLRequest(url: releasesAPIURL)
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
            let releases = try Self.parseReleases(data: data)
            guard let release = Self.latestCompatible(in: releases, osMajor: osMajor) else {
                throw ParseError.noCompatibleRelease(osMajor: osMajor)
            }
            return Self.evaluate(currentVersion: currentVersion, release: release)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
