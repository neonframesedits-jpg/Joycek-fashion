import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Apps (today)

struct AppsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        let s = state.todayStats
        VStack(alignment: .leading, spacing: 14) {
            if !state.accessibilityGranted && state.settings.trackWindowTitles {
                AccessibilityCard()
            }

            Card(title: state.settings.focusAppName) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Format.duration(s.focusSeconds)).font(.system(size: 34, weight: .bold).monospacedDigit())
                    Text("today").foregroundStyle(.secondary)
                    Spacer()
                    if !state.isClockedIn {
                        Text("Tracking runs while clocked in").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Card(title: "Productive vs distracting", trailing: Format.duration(s.tracked) + " tracked") {
                VStack(alignment: .leading, spacing: 8) {
                    CategoryBar(stats: s)
                    HStack(spacing: 14) {
                        legend("Productive", s.productive, .productive)
                        legend("Neutral", s.neutral, .neutral)
                        legend("Distracting", s.distracting, .distracting)
                        if s.uncategorized >= 60 { legend("Other", s.uncategorized, .uncategorized) }
                    }
                    .font(.caption)
                }
            }

            Card(title: "Time by app") {
                let top = Array(s.perApp.prefix(10))
                if top.isEmpty {
                    Text("No app time yet. Clock in and keep working, and this fills in every 5 seconds.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Chart(top) { item in
                        BarMark(x: .value("Minutes", item.seconds / 60), y: .value("App", item.name))
                            .foregroundStyle(Theme.color(for: item.category))
                            .annotation(position: .trailing) {
                                Text(Format.duration(item.seconds)).font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: CGFloat(top.count) * 26 + 10)
                }
            }
        }
    }

    private func legend(_ label: String, _ secs: Double, _ c: AppCategory) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.color(for: c)).frame(width: 10, height: 10)
            Text("\(label) \(Format.duration(secs))")
        }
    }
}

struct CategoryBar: View {
    var stats: DayStats

    var body: some View {
        GeometryReader { geo in
            let total = max(stats.tracked, 1)
            HStack(spacing: 2) {
                ForEach([AppCategory.productive, .neutral, .distracting, .uncategorized]) { c in
                    let v = value(c)
                    if v > 0 {
                        Rectangle().fill(Theme.color(for: c))
                            .frame(width: max(2, geo.size.width * v / total))
                    }
                }
                if stats.tracked == 0 { Rectangle().fill(Color.white.opacity(0.08)) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .frame(height: 12)
    }

    private func value(_ c: AppCategory) -> Double {
        switch c {
        case .productive: return stats.productive
        case .neutral: return stats.neutral
        case .distracting: return stats.distracting
        case .uncategorized: return stats.uncategorized
        }
    }
}

// MARK: - Week

struct WeekDaySummary: Identifiable {
    var id: String { key }
    var key: String
    var date: Date
    var record: DayRecord?
    var tasksDone: Int
    var tasksTotal: Int
    var focusHours: Double
    var productiveMinutes: Int
    var distractingMinutes: Int
    var spent: Double
    var given: Double
}

struct OverrideRow: Identifiable {
    var date: Date
    var entry: OverrideEntry
    var id: String { entry.id }
}

struct WeekView: View {
    @EnvironmentObject var state: AppState
    @State private var weekOffset = 0
    @State private var exportMessage: String?

    var body: some View {
        let days = summaries()
        let overrides = days.flatMap { d in (d.record?.overrides ?? []).map { OverrideRow(date: d.date, entry: $0) } }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { weekOffset -= 1 } label: { Image(systemName: "chevron.left") }
                Text(weekTitle(days)).font(.headline).frame(maxWidth: .infinity)
                Button { weekOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(weekOffset >= 0)
            }
            .buttonStyle(.borderless)

            Card(title: "Hours in \(state.settings.focusAppName)") {
                Chart(days) { d in
                    BarMark(x: .value("Day", Format.weekdayShort.string(from: d.date)),
                            y: .value("Hours", d.focusHours))
                        .foregroundStyle(Theme.accent)
                }
                .chartYAxis { AxisMarks(position: .leading) }
                .frame(height: 120)
            }

            Card(title: "Day by day") {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow {
                        Text("Day"); Text("Tasks"); Text("Resolve"); Text("Out"); Text("Spent"); Text("Family")
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(days) { d in
                        GridRow {
                            Text(Format.weekdayShort.string(from: d.date))
                            Text(d.tasksTotal == 0 ? "—" : "\(d.tasksDone)/\(d.tasksTotal)")
                            Text(d.focusHours > 0 ? String(format: "%.1fh", d.focusHours) : "—")
                            Text(Format.clock(d.record?.clockedOutAt))
                            Text(d.spent > 0 ? Format.money(d.spent) : "—")
                            Text(d.given > 0 ? Format.money(d.given) : "—")
                        }
                        .font(.callout.monospacedDigit())
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        Text("Week").bold()
                        Text("\(days.map(\.tasksDone).reduce(0, +))/\(days.map(\.tasksTotal).reduce(0, +))")
                        Text(String(format: "%.1fh", days.map(\.focusHours).reduce(0, +)))
                        Text("")
                        Text(Format.money(days.map(\.spent).reduce(0, +))).bold()
                        Text(Format.money(days.map(\.given).reduce(0, +))).bold()
                    }
                    .font(.callout.monospacedDigit())
                }
            }

            Card(title: "Overrides", trailing: "\(overrides.filter { !$0.entry.simulated }.count)") {
                if overrides.isEmpty {
                    Text("None this week.").font(.callout).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(overrides) { row in
                            let date = row.date
                            let o = row.entry
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(Format.weekdayShort.string(from: date)) \(Format.clock(o.time)) · \(o.kind == .moreTime ? "+\(o.minutes) min" : "Emergency close")\(o.simulated ? " · simulated" : "")")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                Text(o.reason).font(.callout)
                            }
                        }
                    }
                }
            }

            HStack {
                Button { exportCSV(days) } label: { Label("Export week as CSV", systemImage: "square.and.arrow.up") }
                if let exportMessage { Text(exportMessage).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func weekStart() -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday
        let today = Calendar.current.startOfDay(for: Date())
        let start = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        return Calendar.current.date(byAdding: .day, value: weekOffset * 7, to: start) ?? start
    }

    private func summaries() -> [WeekDaySummary] {
        let start = weekStart()
        return (0..<7).compactMap { i -> WeekDaySummary? in
            guard let date = Calendar.current.date(byAdding: .day, value: i, to: start) else { return nil }
            let key = Store.dayKey(date)
            let rec = state.record(for: key)
            var summary = WeekDaySummary(key: key, date: date, record: rec, tasksDone: 0, tasksTotal: 0,
                                         focusHours: 0, productiveMinutes: 0, distractingMinutes: 0, spent: 0, given: 0)
            if let rec {
                let tasks = state.historicalTasks(for: rec)
                let s = state.stats(for: rec, tasks: tasks)
                summary.tasksDone = s.tasksDone
                summary.tasksTotal = s.tasksTotal
                summary.focusHours = s.focusSeconds / 3600
                summary.productiveMinutes = Int(s.productive / 60)
                summary.distractingMinutes = Int(s.distracting / 60)
                summary.spent = rec.answers?.moneySpent ?? 0
                summary.given = rec.answers?.givenToFamily ?? 0
            }
            return summary
        }
    }

    private func weekTitle(_ days: [WeekDaySummary]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        let f = DateFormatter()
        f.dateFormat = "d MMM"
        return "\(f.string(from: first.date)) – \(f.string(from: last.date))"
    }

    private func exportCSV(_ days: [WeekDaySummary]) {
        var lines = [CSV.row(["date", "weekday", "tasks_done", "tasks_total", "resolve_hours", "productive_min",
                              "distracting_min", "clock_in", "clock_out", "money_spent_ngn", "given_to_family_ngn",
                              "overrides", "override_reasons", "what_i_got_done", "first_task_tomorrow"])]
        let weekday = DateFormatter()
        weekday.dateFormat = "EEEE"
        for d in days {
            let r = d.record
            let real = r?.realOverrides ?? []
            lines.append(CSV.row([
                d.key, weekday.string(from: d.date), "\(d.tasksDone)", "\(d.tasksTotal)",
                String(format: "%.2f", d.focusHours), "\(d.productiveMinutes)", "\(d.distractingMinutes)",
                r?.firstClockIn.map { Format.time.string(from: $0) } ?? "",
                r?.clockedOutAt.map { Format.time.string(from: $0) } ?? "",
                String(format: "%.0f", d.spent), String(format: "%.0f", d.given),
                "\(real.count)",
                real.map { "\(Format.time.string(from: $0.time)) \($0.kind == .moreTime ? "+\($0.minutes)m" : "emergency close"): \($0.reason)" }.joined(separator: " | "),
                r?.answers?.accomplished ?? "", r?.answers?.firstTaskTomorrow ?? "",
            ]))
        }
        lines.append(CSV.row(["TOTAL", "", "\(days.map(\.tasksDone).reduce(0, +))", "\(days.map(\.tasksTotal).reduce(0, +))",
                              String(format: "%.2f", days.map(\.focusHours).reduce(0, +)), "", "", "", "",
                              String(format: "%.0f", days.map(\.spent).reduce(0, +)),
                              String(format: "%.0f", days.map(\.given).reduce(0, +)), "", "", "", ""]))
        let csv = lines.joined(separator: "\n") + "\n"

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "clock-out-week-\(days.first?.key ?? "export").csv"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            exportMessage = "Saved \(url.lastPathComponent)"
        } catch {
            exportMessage = "Couldn't save: \(error.localizedDescription)"
        }
    }
}
