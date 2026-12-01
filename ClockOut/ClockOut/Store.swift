import Foundation

/// All data lives in ~/Library/Application Support/ClockOut/ as plain JSON files:
///   plan.json        – your editable daily template
///   settings.json    – app categories and preferences
///   days/YYYY-MM-DD.json – one file per day (tasks, clock in/out, answers, overrides, app usage)
final class Store {
    static let shared = Store()

    let directory: URL
    let daysDirectory: URL
    var planURL: URL { directory.appendingPathComponent("plan.json") }
    var settingsURL: URL { directory.appendingPathComponent("settings.json") }

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date) -> String { dayKeyFormatter.string(from: date) }
    static func date(fromKey key: String) -> Date? { dayKeyFormatter.date(from: key) }

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("ClockOut", isDirectory: true)
        daysDirectory = directory.appendingPathComponent("days", isDirectory: true)
        try? FileManager.default.createDirectory(at: daysDirectory, withIntermediateDirectories: true)
    }

    // MARK: Plan

    /// Loads plan.json, writing the seed template the first time. Returns an error message if the file can't be parsed.
    func loadPlan() -> (PlanFile, String?) {
        if !FileManager.default.fileExists(atPath: planURL.path) {
            let seed = DefaultPlan.seed
            if let data = try? encoder.encode(seed) { try? data.write(to: planURL, options: .atomic) }
            return (seed, nil)
        }
        do {
            let data = try Data(contentsOf: planURL)
            return (try decoder.decode(PlanFile.self, from: data), nil)
        } catch {
            return (DefaultPlan.seed, "plan.json couldn't be read, so the built-in template is showing. Check the file for a typo (missing comma or quote). \(error.localizedDescription)")
        }
    }

    func planModificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: planURL.path))?[.modificationDate] as? Date
    }

    func resetPlan() {
        if let data = try? encoder.encode(DefaultPlan.seed) { try? data.write(to: planURL, options: .atomic) }
    }

    // MARK: Settings

    func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let s = try? decoder.decode(AppSettings.self, from: data) else { return AppSettings() }
        return s
    }

    func saveSettings(_ s: AppSettings) {
        if let data = try? encoder.encode(s) { try? data.write(to: settingsURL, options: .atomic) }
    }

    // MARK: Days

    private func url(forDay key: String) -> URL { daysDirectory.appendingPathComponent("\(key).json") }

    func loadDay(_ key: String) -> DayRecord? {
        guard let data = try? Data(contentsOf: url(forDay: key)) else { return nil }
        return try? decoder.decode(DayRecord.self, from: data)
    }

    func loadOrCreateDay(_ key: String) -> DayRecord {
        loadDay(key) ?? DayRecord(date: key)
    }

    func saveDay(_ record: DayRecord) {
        do {
            let data = try encoder.encode(record)
            try data.write(to: url(forDay: record.date), options: .atomic)
        } catch {
            NSLog("ClockOut: failed to save day \(record.date): \(error)")
        }
    }
}
