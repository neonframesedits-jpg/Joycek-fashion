import Foundation

// MARK: - Plan (plan.json)

/// One time block in the daily template. Every block is a tickable task unless `isTask` is false.
struct PlanBlock: Codable, Hashable, Identifiable {
    var start: String          // "HH:mm"
    var end: String?           // "HH:mm", optional
    var title: String
    var isTask: Bool?          // default true
    var notify: Bool?          // default true – gentle notification at `start`

    var id: String { "tpl|\(start)|\(title)" }
    var countsAsTask: Bool { isTask ?? true }
    var wantsNotification: Bool { notify ?? true }

    var timeLabel: String {
        if let end { return "\(start)–\(end)" }
        return start
    }
}

struct DayTemplate: Codable, Hashable {
    /// Time the clock-out overlay appears ("17:00"). nil = no overlay that day.
    var clockOut: String?
    var blocks: [PlanBlock]
}

/// The editable plan file. Keys of `days` are "monday" … "sunday", or "weekday"
/// (used for Monday–Friday unless that specific day is also present).
struct PlanFile: Codable {
    var about: String?
    var days: [String: DayTemplate]

    static let weekdayKeys = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    func template(for date: Date, calendar: Calendar = .current) -> DayTemplate {
        let weekday = calendar.component(.weekday, from: date) // 1 = Sunday
        let key = PlanFile.weekdayKeys[weekday - 1]
        if let t = days[key] { return t }
        if (2...6).contains(weekday), let t = days["weekday"] { return t }
        return DayTemplate(clockOut: nil, blocks: [])
    }
}

// MARK: - Tasks

enum TaskStatus: String, Codable {
    case pending, done, skipped
}

struct OneOffTask: Codable, Hashable, Identifiable {
    var id: String = "oneoff|" + UUID().uuidString
    var title: String
    var time: String?   // optional "HH:mm"
}

/// A task as shown in the UI (template block or one-off), with its status for that day.
struct TaskItem: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var time: String?
    var isOneOff: Bool
    var status: TaskStatus
}

// MARK: - Day record (days/yyyy-MM-dd.json)

struct WorkSession: Codable, Hashable {
    var start: Date
    var end: Date?
}

struct ClockOutAnswers: Codable, Hashable {
    var accomplished: String = ""
    var firstTaskTomorrow: String = ""
    var moneySpent: Double = 0
    var givenToFamily: Double = 0
}

struct OverrideEntry: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case moreTime        // "Emergency — I need more time"
        case emergencyClose  // hidden Cmd+Shift+Option+Q
    }
    var id: String = UUID().uuidString
    var time: Date
    var kind: Kind
    var reason: String
    var minutes: Int
    var simulated: Bool = false
}

/// A stretch of time spent in one app/window. Consecutive 5-second samples are merged.
struct UsageSegment: Codable, Hashable {
    var start: Date
    var end: Date
    var app: String
    var bundleID: String?
    var title: String?

    var seconds: Double { max(0, end.timeIntervalSince(start)) }
}

struct DayRecord: Codable {
    var date: String
    var taskStatus: [String: TaskStatus] = [:]
    var oneOffs: [OneOffTask] = []
    var sessions: [WorkSession] = []
    var clockedOutAt: Date?
    var answers: ClockOutAnswers?
    var overrides: [OverrideEntry] = []
    var segments: [UsageSegment] = []
    var coachNote: String?
    /// Snapshot of the day's tasks, refreshed on every save, so history survives later plan edits.
    var taskSnapshot: [TaskItem]?

    init(date: String) { self.date = date }

    // Tolerant decoding: missing keys fall back to defaults, so hand-edited files still load.
    enum CodingKeys: String, CodingKey {
        case date, taskStatus, oneOffs, sessions, clockedOutAt, answers, overrides, segments, coachNote, taskSnapshot
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        taskStatus = try c.decodeIfPresent([String: TaskStatus].self, forKey: .taskStatus) ?? [:]
        oneOffs = try c.decodeIfPresent([OneOffTask].self, forKey: .oneOffs) ?? []
        sessions = try c.decodeIfPresent([WorkSession].self, forKey: .sessions) ?? []
        clockedOutAt = try c.decodeIfPresent(Date.self, forKey: .clockedOutAt)
        answers = try c.decodeIfPresent(ClockOutAnswers.self, forKey: .answers)
        overrides = try c.decodeIfPresent([OverrideEntry].self, forKey: .overrides) ?? []
        segments = try c.decodeIfPresent([UsageSegment].self, forKey: .segments) ?? []
        coachNote = try c.decodeIfPresent(String.self, forKey: .coachNote)
        taskSnapshot = try c.decodeIfPresent([TaskItem].self, forKey: .taskSnapshot)
    }

    var isClockedIn: Bool { sessions.last.map { $0.end == nil } ?? false }
    var firstClockIn: Date? { sessions.first?.start }

    var realOverrides: [OverrideEntry] { overrides.filter { !$0.simulated } }
    var moreTimeCount: Int { realOverrides.filter { $0.kind == .moreTime }.count }
    var emergencyClosed: Bool { realOverrides.contains { $0.kind == .emergencyClose } }

    /// The overlay stays away until this time after an override.
    var overrideUntil: Date? {
        guard let last = realOverrides.filter({ $0.kind == .moreTime }).last else { return nil }
        return last.time.addingTimeInterval(TimeInterval(last.minutes * 60))
    }
}

// MARK: - Settings (settings.json)

enum AppCategory: String, Codable, CaseIterable, Identifiable {
    case productive, neutral, distracting, uncategorized
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// First matching rule wins. Empty fields match anything; matching is case-insensitive "contains".
struct CategoryRule: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var appContains: String
    var titleContains: String
    var category: AppCategory

    func matches(app: String, title: String?) -> Bool {
        let a = appContains.trimmingCharacters(in: .whitespaces)
        let t = titleContains.trimmingCharacters(in: .whitespaces)
        if a.isEmpty && t.isEmpty { return false }
        if !a.isEmpty && app.range(of: a, options: .caseInsensitive) == nil { return false }
        if !t.isEmpty {
            guard let title, title.range(of: t, options: .caseInsensitive) != nil else { return false }
        }
        return true
    }
}

struct AppSettings: Codable {
    var rules: [CategoryRule] = AppSettings.defaultRules
    var blockNotifications: Bool = true
    var idleThresholdMinutes: Double = 3
    var trackWindowTitles: Bool = true
    var focusAppName: String = "DaVinci Resolve"

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        rules = try c.decodeIfPresent([CategoryRule].self, forKey: .rules) ?? d.rules
        blockNotifications = try c.decodeIfPresent(Bool.self, forKey: .blockNotifications) ?? d.blockNotifications
        idleThresholdMinutes = try c.decodeIfPresent(Double.self, forKey: .idleThresholdMinutes) ?? d.idleThresholdMinutes
        trackWindowTitles = try c.decodeIfPresent(Bool.self, forKey: .trackWindowTitles) ?? d.trackWindowTitles
        focusAppName = try c.decodeIfPresent(String.self, forKey: .focusAppName) ?? d.focusAppName
    }

    enum CodingKeys: String, CodingKey {
        case rules, blockNotifications, idleThresholdMinutes, trackWindowTitles, focusAppName
    }

    func category(app: String, title: String?) -> AppCategory {
        rules.first { $0.matches(app: app, title: title) }?.category ?? .uncategorized
    }

    static var defaultRules: [CategoryRule] {
        [
            // Productive apps
            CategoryRule(appContains: "DaVinci Resolve", titleContains: "", category: .productive),
            CategoryRule(appContains: "Blender", titleContains: "", category: .productive),
            CategoryRule(appContains: "Terminal", titleContains: "", category: .productive),
            CategoryRule(appContains: "Code", titleContains: "", category: .productive),       // VS Code (and Xcode)
            CategoryRule(appContains: "Claude", titleContains: "", category: .productive),
            // Productive sites in any browser (matched on the window title)
            CategoryRule(appContains: "", titleContains: "Fiverr", category: .productive),
            CategoryRule(appContains: "", titleContains: "Upwork", category: .productive),
            CategoryRule(appContains: "", titleContains: "YouTube Studio", category: .productive),
            CategoryRule(appContains: "", titleContains: "TikTok Studio", category: .productive),
            // Distracting sites (after the Studio rules, so your channel studio stays productive)
            CategoryRule(appContains: "", titleContains: "YouTube", category: .distracting),
            CategoryRule(appContains: "", titleContains: "Instagram", category: .distracting),
            CategoryRule(appContains: "", titleContains: "/ X", category: .distracting),
            CategoryRule(appContains: "", titleContains: "Twitter", category: .distracting),
            CategoryRule(appContains: "", titleContains: "TikTok", category: .distracting),
            // Neutral apps
            CategoryRule(appContains: "Finder", titleContains: "", category: .neutral),
            CategoryRule(appContains: "Mail", titleContains: "", category: .neutral),
            CategoryRule(appContains: "Notes", titleContains: "", category: .neutral),
        ]
    }
}
