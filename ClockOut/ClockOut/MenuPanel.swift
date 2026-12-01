import AppKit
import SwiftUI

struct MenuPanel: View {
    @EnvironmentObject var state: AppState
    @State private var tab: Tab = .today

    enum Tab: String, CaseIterable, Identifiable {
        case today = "Today", apps = "Apps", week = "Week"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Clock Out").font(.headline)
                Spacer()
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
                Button { SettingsWindowController.shared.show(state: state) } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                .help("Settings")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.4)

            ScrollView {
                Group {
                    switch tab {
                    case .today: TodayView()
                    case .apps: AppsView()
                    case .week: WeekView()
                    }
                }
                .padding(16)
            }

            Divider().opacity(0.4)
            HStack {
                Button("Simulate clock-out") { state.simulateClockOut() }
                    .help("Debug: show the 17:00 overlay now")
                Spacer()
                Button("Quit") { state.shutdown(); NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .frame(width: 440, height: 640)
        .background(Theme.background)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}

// MARK: - Today

struct TodayView: View {
    @EnvironmentObject var state: AppState
    @State private var newTitle = ""
    @State private var newTime = ""
    @State private var newDate = Date()
    @State private var showAdd = false

    var body: some View {
        let tasks = state.todayTasks
        let stats = state.todayStats
        VStack(alignment: .leading, spacing: 14) {
            if let err = state.planError {
                Text(err).font(.caption).foregroundStyle(.red)
            }
            if !state.accessibilityGranted && state.settings.trackWindowTitles {
                AccessibilityCard()
            }

            // Clock in / status
            HStack(spacing: 14) {
                ProgressRing(progress: stats.progress, size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.title3.weight(.semibold))
                    Text(statusLine).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if state.isClockedIn {
                    Label("Clocked in", systemImage: "record.circle").foregroundStyle(Theme.accent).font(.callout)
                } else {
                    Button("Clock in") { state.clockIn() }
                        .buttonStyle(.borderedProminent)
                }
            }

            Card(title: "Today's plan", trailing: "\(stats.tasksDone) of \(stats.tasksTotal) done") {
                VStack(alignment: .leading, spacing: 2) {
                    if tasks.isEmpty {
                        Text("Nothing planned. Edit plan.json in Settings, or add a one-off task.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(tasks) { TaskRow(task: $0) }
                }
            }

            addTaskSection

            Card(title: "Feedback") {
                FeedbackList(lines: state.feedbackLines(endOfDay: false))
            }

            if let note = state.today.coachNote {
                Card(title: "Coaching note from Claude") { Text(note).fixedSize(horizontal: false, vertical: true) }
            }
            if let status = state.coachStatus {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }

            if state.today.clockedOutAt != nil, let a = state.today.answers {
                Card(title: "Your shutdown notes") {
                    VStack(alignment: .leading, spacing: 6) {
                        if !a.accomplished.isEmpty { Text("Done: \(a.accomplished)") }
                        if !a.firstTaskTomorrow.isEmpty { Text("First tomorrow: \(a.firstTaskTomorrow)") }
                        Text("Spent \(Format.money(a.moneySpent)) · Family \(Format.money(a.givenToFamily))")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
        }
    }

    private var statusLine: String {
        let t = state.today
        if let out = t.clockedOutAt { return "Clocked out at \(Format.clock(out))" }
        if t.isClockedIn, let first = t.firstClockIn {
            var s = "Since \(Format.clock(first))"
            if let co = state.todayTemplate.clockOut { s += " · clock out \(co)" }
            return s
        }
        if let co = state.todayTemplate.clockOut { return "Not clocked in · clock out \(co)" }
        return "Not clocked in"
    }

    private var addTaskSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showAdd {
                Card(title: "Add a one-off task") {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Task", text: $newTitle).textFieldStyle(.roundedBorder)
                        HStack {
                            TextField("Time (HH:mm, optional)", text: $newTime)
                                .textFieldStyle(.roundedBorder).frame(width: 170)
                            DatePicker("", selection: $newDate, displayedComponents: .date).labelsHidden()
                        }
                        HStack {
                            Button("Cancel") { showAdd = false }
                            Spacer()
                            Button("Add") {
                                let time = newTime.trimmingCharacters(in: .whitespaces)
                                state.addOneOff(title: newTitle, time: time.isEmpty ? nil : time, on: newDate)
                                newTitle = ""; newTime = ""; newDate = Date(); showAdd = false
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        if !newTime.isEmpty && AppState.minutes(newTime) == nil {
                            Text("Use 24-hour time like 14:30.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Button { showAdd = true } label: { Label("Add one-off task", systemImage: "plus") }
                    .buttonStyle(.borderless)
            }
        }
    }
}

struct AccessibilityCard: View {
    var body: some View {
        Card(title: "Optional: window titles") {
            VStack(alignment: .leading, spacing: 8) {
                Text("To tell Fiverr from YouTube inside your browser, Clock Out reads the title of the window in front (like \"Fiverr – Messages\"). macOS calls this Accessibility access. Clock Out never takes screenshots or records your screen, and titles never leave your Mac.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Grant access…") { ActivityTracker.requestAccessibility() }
                        .buttonStyle(.borderedProminent)
                    Button("Open System Settings") { ActivityTracker.openAccessibilitySettings() }
                }
            }
        }
    }
}
