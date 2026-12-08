import Foundation
import os

/// Atomic JSON persistence for BarTidyPreferences under ~/Library/Application Support/BarTidy/preferences.json.
public final class PreferencesStore {
    private static let logger = Logger(subsystem: "BarTidy", category: "PreferencesStore")

    public let fileURL: URL
    /// Where an undecodable preferences file is moved so the next save cannot destroy the user's rules.
    public var corruptBackupURL: URL { fileURL.appendingPathExtension("bak") }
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
            Self.logger.error("Failed to load preferences: \(error.localizedDescription, privacy: .public)")
            backUpCorruptFile()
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

    /// Moves the unreadable file aside so the defaults written by the next `save` never destroy the original.
    private func backUpCorruptFile() {
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: corruptBackupURL.path) {
                try fm.removeItem(at: corruptBackupURL)
            }
            try fm.moveItem(at: fileURL, to: corruptBackupURL)
            Self.logger.notice("Backed up unreadable preferences to \(self.corruptBackupURL.path, privacy: .public)")
        } catch {
            Self.logger.error("Failed to back up unreadable preferences: \(error.localizedDescription, privacy: .public)")
        }
    }
}
