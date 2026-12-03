import Foundation

/// Atomic JSON persistence for BarTidyPreferences under ~/Library/Application Support/BarTidy/preferences.json.
public final class PreferencesStore {
    public let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.fileURL = base
                .appendingPathComponent("BarTidy", isDirectory: true)
                .appendingPathComponent("preferences.json")
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = enc
        self.decoder = JSONDecoder()
    }

    public func load() -> BarTidyPreferences {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return BarTidyPreferences()
        }
        do {
            let data = try Data(contentsOf: fileURL)
            return try decoder.decode(BarTidyPreferences.self, from: data)
        } catch {
            return BarTidyPreferences()
        }
    }

    @discardableResult
    public func save(_ preferences: BarTidyPreferences) -> Bool {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try encoder.encode(preferences)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
