import Foundation
import ResonanceCore

/// Local, bounded history. The Android app keeps at most 2,000 rows in Room;
/// this store keeps the same ceiling in a single JSON file written atomically.
/// Response bodies, cookies, authorization and request headers never enter the
/// file: `ProbeMeasurement` already excludes them by construction.
public actor HistoryStore {
    public static let maxEntries = 2_000

    private struct StoredHistory: Codable {
        var nextID: Int64
        var measurements: [ProbeMeasurement]
    }

    private let fileURL: URL
    private let maxEntries: Int
    private var nextID: Int64
    private var records: [ProbeMeasurement]

    public init(fileURL: URL, maxEntries: Int = HistoryStore.maxEntries) {
        self.fileURL = fileURL
        self.maxEntries = max(1, maxEntries)
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(StoredHistory.self, from: data) {
            self.records = Self.sorted(stored.measurements)
            self.nextID = max(stored.nextID, (stored.measurements.map(\.id).max() ?? 0) + 1)
        } else {
            self.records = []
            self.nextID = 1
        }
        self.records = Array(self.records.prefix(self.maxEntries))
    }

    public func all() -> [ProbeMeasurement] {
        records
    }

    public func count() -> Int {
        records.count
    }

    /// Assigns the surrogate id, trims the oldest rows and persists atomically.
    /// A completed failure is a measurement and is stored exactly like a
    /// success; only cancellation is excluded, by the caller.
    @discardableResult
    public func append(_ measurement: ProbeMeasurement) throws -> ProbeMeasurement {
        var stored = measurement
        if stored.id <= 0 {
            stored.id = nextID
            nextID += 1
        } else {
            nextID = max(nextID, stored.id + 1)
        }
        records.append(stored)
        records = Array(Self.sorted(records).prefix(maxEntries))
        try persist()
        return stored
    }

    public func clear() throws {
        records.removeAll()
        nextID = 1
        try persist()
    }

    public func snapshot() -> [ProbeMeasurement] {
        records
    }

    private func persist() throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stored = StoredHistory(nextID: nextID, measurements: records)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(stored)
        try data.write(to: fileURL, options: .atomic)
    }

    private static func sorted(_ values: [ProbeMeasurement]) -> [ProbeMeasurement] {
        values.sorted {
            if $0.startedAtEpochMillis != $1.startedAtEpochMillis {
                return $0.startedAtEpochMillis > $1.startedAtEpochMillis
            }
            return $0.id > $1.id
        }
    }
}

/// The only persisted setting, matching Android DataStore: the last normalized
/// target. It is written after a completed measurement, not on every keystroke.
public actor SettingsStore {
    private struct StoredSettings: Codable {
        var lastTarget: String
    }

    private let fileURL: URL
    private var lastTargetValue: String

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(StoredSettings.self, from: data) {
            self.lastTargetValue = stored.lastTarget
        } else {
            self.lastTargetValue = ""
        }
    }

    public func lastTarget() -> String {
        lastTargetValue
    }

    public func saveLastTarget(_ target: String) throws {
        lastTargetValue = target
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(StoredSettings(lastTarget: target))
        try data.write(to: fileURL, options: .atomic)
    }
}

public enum ResonanceStoreLocation {
    /// Application Support/Resonance on Apple platforms. Tests inject a
    /// temporary directory instead, so this never runs on Linux CI.
    public static func applicationSupport(fileManager: FileManager = .default) throws -> URL {
        let root = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        var folder = root.appendingPathComponent("Resonance", isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        #if canImport(Darwin)
        // Android excludes both stores from backup. Keep the same promise on
        // iOS instead of allowing measurements into an iCloud backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        #endif
        return folder
    }
}
