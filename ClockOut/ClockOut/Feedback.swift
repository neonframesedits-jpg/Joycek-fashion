import Foundation

struct AppUsage: Identifiable {
    var name: String
    var seconds: Double
    var category: AppCategory
    var id: String { name }
}

/// Numbers computed from a day's record.
struct DayStats {
    var focusSeconds: Double = 0
    var productive: Double = 0
    var neutral: Double = 0
    var distracting: Double = 0
    var uncategorized: Double = 0
    var perApp: [AppUsage] = []
    var distractingByHour: [Int: Double] = [:]
    var tasksDone = 0
    var tasksSkipped = 0
    var tasksTotal = 0

    var tracked: Double { productive + neutral + distracting + uncategorized }
    var progress: Double { tasksTotal == 0 ? 0 : Double(tasksDone) / Double(tasksTotal) }

    static func compute(record: DayRecord, tasks: [TaskItem], settings: AppSettings) -> DayStats {
        var s = DayStats()
        var apps: [String: (Double, [AppCategory: Double])] = [:]
        let cal = Calendar.current

        for seg in record.segments {
            let secs = seg.seconds
            let cat = settings.category(app: seg.app, title: seg.title)
            switch cat {
            case .productive: s.productive += secs
            case .neutral: s.neutral += secs
            case .distracting:
                s.distracting += secs
                s.distractingByHour[cal.component(.hour, from: seg.start), default: 0] += secs
            case .uncategorized: s.uncategorized += secs
            }
            if seg.app.range(of: settings.focusAppName, options: .caseInsensitive) != nil {
                s.focusSeconds += secs
            }
            // Per-app totals; the bar colour uses whichever category dominated that app today.
            var entry = apps[seg.app] ?? (0, [:])
            entry.0 += secs
            entry.1[cat, default: 0] += secs
            apps[seg.app] = entry
        }

        s.perApp = apps.map { entry -> AppUsage in
            let dominant = entry.value.1.max { $0.value < $1.value }?.key ?? .uncategorized
            return AppUsage(name: entry.key, seconds: entry.value.0, category: dominant)
        }
        .sorted { $0.seconds > $1.seconds }

        s.tasksTotal = tasks.count
        s.tasksDone = tasks.filter { $0.status == .done }.count
        s.tasksSkipped = tasks.filter { $0.status == .skipped }.count
        return s
    }
}

enum Format {
    /// 4h 12m / 35m / 0m
    static func duration(_ seconds: Double) -> String {
        let total = Int((seconds / 60).rounded())
        let h = total / 60, m = total % 60
        if h > 0 { return "\(h)h \(String(format: "%02d", m))m" }
        return "\(m)m"
    }

    static func minutesPhrase(_ seconds: Double) -> String {
        let mins = Int((abs(seconds) / 60).rounded())
        if mins >= 60 {
            let h = mins / 60, m = mins % 60
            return m == 0 ? "\(h)h" : "\(h)h \(m)m"
        }
        return "\(mins) min"
    }

    static let naira: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    static func money(_ value: Double) -> String {
        "₦" + (naira.string(from: NSNumber(value: value)) ?? "\(Int(value))")
    }

    static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    static func clock(_ date: Date?) -> String { date.map { time.string(from: $0) } ?? "—" }

    static let weekdayShort: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE d"
        return f
    }()
}

/// Plain-language, rule-based feedback. Encouraging but honest — no guilt language.
enum FeedbackEngine {
    struct PastDay {
        var record: DayRecord
        var tasks: [TaskItem]
        var stats: DayStats
    }

    static func lines(today: DayRecord,
                      todayTasks: [TaskItem],
                      todayStats: DayStats,
                      previousDays: [PastDay],   // most recent first, excluding today
                      settings: AppSettings,
                      isEndOfDay: Bool) -> [String] {
        var out: [String] = []
        let focus = settings.focusAppName

        // 1. Focus app time, compared with the last day that had tracked time.
        let lastTracked = previousDays.first { $0.stats.tracked > 0 }
        if todayStats.focusSeconds >= 60 {
            var line = "You spent \(Format.duration(todayStats.focusSeconds)) in \(focus)"
            if let prev = lastTracked {
                let diff = todayStats.focusSeconds - prev.stats.focusSeconds
                let label = isYesterday(prev.record.date, relativeTo: today.date) ? "yesterday" : "last time"
                if abs(diff) < 5 * 60 {
                    line += " — about the same as \(label)."
                } else if diff > 0 {
                    line += " — \(Format.minutesPhrase(diff)) more than \(label)."
                } else {
                    line += " — \(Format.minutesPhrase(diff)) less than \(label)."
                }
            } else {
                line += "."
            }
            out.append(line)
        } else if todayStats.tracked > 30 * 60 {
            out.append("No \(focus) time logged yet today. A short editing session still counts.")
        }

        // 2. Tasks.
        if todayStats.tasksTotal > 0 {
            if todayStats.tasksDone == todayStats.tasksTotal {
                out.append("You finished all \(todayStats.tasksTotal) tasks. Clean sweep.")
            } else {
                var line = "You finished \(todayStats.tasksDone) of \(todayStats.tasksTotal) tasks."
                if let streak = longestMissStreak(todayTasks: todayTasks, previousDays: previousDays, isEndOfDay: isEndOfDay),
                   streak.days >= 2 {
                    line += " \(streak.name) was skipped \(streak.days) days in a row."
                }
                out.append(line)
            }
        }

        // 3. Distracting time.
        if todayStats.distracting >= 60 {
            var line = "Distracting apps: \(Format.minutesPhrase(todayStats.distracting))"
            if let peak = todayStats.distractingByHour.max(by: { $0.value < $1.value }),
               peak.value / todayStats.distracting >= 0.4 {
                line += ", mostly between \(String(format: "%02d", peak.key)):00 and \(String(format: "%02d", (peak.key + 1) % 24)):00."
            } else {
                line += ", spread across the day."
            }
            out.append(line)
        } else if todayStats.tracked > 30 * 60 {
            out.append("No distracting apps logged. Strong focus.")
        }

        // 4. Productive share.
        if todayStats.tracked > 15 * 60 {
            let pct = Int((todayStats.productive / todayStats.tracked * 100).rounded())
            out.append("Productive time: \(Format.duration(todayStats.productive)) (\(pct)% of tracked time).")
        }

        // 5. Overrides — stated plainly.
        let more = today.moreTimeCount
        if more > 0 {
            out.append("You took \(more) extension\(more == 1 ? "" : "s") today. Worth asking tomorrow whether the plan needs more room.")
        }

        if out.isEmpty {
            out.append("Nothing tracked yet today. Clock in when you start and the numbers will fill in.")
        }
        return out
    }

    /// Finds the template task that has gone undone for the most consecutive days.
    private static func longestMissStreak(todayTasks: [TaskItem], previousDays: [PastDay], isEndOfDay: Bool) -> (name: String, days: Int)? {
        var best: (String, Int)? = nil
        for task in todayTasks where !task.isOneOff && task.status != .done {
            // Today only counts as missed if explicitly skipped, or the day is over.
            guard task.status == .skipped || isEndOfDay else { continue }
            var days = 1
            for past in previousDays {
                guard let t = past.tasks.first(where: { $0.title == task.title }) else { break }
                if t.status == .done { break }
                days += 1
            }
            if days > (best?.1 ?? 0) { best = (blockName(task.title), days) }
        }
        return best.map { (name: $0.0, days: $0.1) }
    }

    /// "Growth: Fiverr, job bids…" → "Growth block".
    static func blockName(_ title: String) -> String {
        if let colon = title.firstIndex(of: ":") {
            return String(title[..<colon]) + " block"
        }
        return "\"\(title)\""
    }

    private static func isYesterday(_ key: String, relativeTo todayKey: String) -> Bool {
        guard let d = Store.date(fromKey: key), let t = Store.date(fromKey: todayKey) else { return false }
        return Calendar.current.dateComponents([.day], from: d, to: t).day == 1
    }
}
