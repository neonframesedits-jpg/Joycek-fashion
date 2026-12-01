import AppKit
import Combine
import Foundation

/// Central state: today's record, plan, settings, the 5-second tick (tracking + schedule), clock in/out and overrides.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published private(set) var plan: PlanFile
    @Published private(set) var planError: String?
    @Published var settings: AppSettings { didSet { store.saveSettings(settings); pastCache.removeAll() } }
    @Published private(set) var today: DayRecord
    @Published private(set) var now = Date()
    @Published private(set) var accessibilityGranted = ActivityTracker.accessibilityGranted
    @Published private(set) var overlayVisible = false
    @Published private(set) var overlaySimulated = false
    @Published var draft = ClockOutAnswers()
    @Published private(set) var coachStatus: String?
    @Published private(set) var hasAPIKey = Keychain.readAPIKey() != nil

    let maxExtensions = 2
    let sampleInterval: TimeInterval = 5

    private let store = Store.shared
    private let tracker = ActivityTracker()
    private let overlay = OverlayController()
    private var timer: Timer?
    private var dirty = false
    private var lastSave = Date()
    private var firedKeys: Set<String> = []
    private var planModDate: Date?
    private var started = false
    /// Past days don't change during the day, so feedback doesn't re-read them on every refresh.
    private var pastCache: [String: [FeedbackEngine.PastDay]] = [:]

    private init() {
        let (p, err) = Store.shared.loadPlan()
        plan = p
        planError = err
        settings = Store.shared.loadSettings()
        today = Store.shared.loadOrCreateDay(Store.dayKey(Date()))
        planModDate = Store.shared.planModificationDate()
        if let a = today.answers { draft = a }
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        Notifier.shared.setUp()
        let t = Timer(timeInterval: sampleInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    func shutdown() {
        if today.isClockedIn {
            // Quitting while clocked in: keep the session open so tracking resumes on relaunch,
            // but don't credit the time the app wasn't running.
            tracker.reset()
        }
        save(force: true)
    }

    // MARK: Tick

    private func tick() {
        let date = Date()
        now = date
        accessibilityGranted = ActivityTracker.accessibilityGranted

        rollOverIfNeeded(date)
        reloadPlanIfChanged()

        if today.isClockedIn {
            tracker.sample(now: date, interval: sampleInterval, settings: settings, record: &today)
            dirty = true
        }

        checkSchedule(date)

        if dirty && date.timeIntervalSince(lastSave) > 30 { save() }
    }

    private func rollOverIfNeeded(_ date: Date) {
        let key = Store.dayKey(date)
        guard key != today.date else { return }
        let wasClockedIn = today.isClockedIn
        if wasClockedIn { today.sessions[today.sessions.count - 1].end = date }
        save(force: true)
        today = store.loadOrCreateDay(key)
        draft = today.answers ?? ClockOutAnswers()
        firedKeys.removeAll()
        pastCache.removeAll()
        tracker.reset()
        if wasClockedIn { today.sessions.append(WorkSession(start: date)) }
        save(force: true)
    }

    private func reloadPlanIfChanged() {
        let mod = store.planModificationDate()
        if mod != planModDate {
            planModDate = mod
            reloadPlan()
        }
    }

    func reloadPlan() {
        let (p, err) = store.loadPlan()
        plan = p
        planError = err
        planModDate = store.planModificationDate()
    }

    // MARK: Schedule (block notifications, 10-minute warning, overlay)

    var todayTemplate: DayTemplate { plan.template(for: now) }

    static func minutes(_ hhmm: String) -> Int? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    private func checkSchedule(_ date: Date) {
        let cal = Calendar.current
        let nowMin = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        let template = plan.template(for: date)

        // Gentle notification at the start of each block (only within 2 minutes, so waking from sleep doesn't spam).
        if settings.blockNotifications {
            for block in template.blocks where block.wantsNotification {
                guard let start = AppState.minutes(block.start), nowMin >= start, nowMin < start + 2 else { continue }
                let key = "block|\(today.date)|\(block.id)"
                if firedKeys.insert(key).inserted {
                    let detail = block.end.map { "Until \($0)." } ?? "Starting now."
                    Notifier.shared.send(title: block.title, body: detail, id: key)
                }
            }
        }

        guard let coString = template.clockOut, let co = AppState.minutes(coString), today.clockedOutAt == nil else { return }

        // 10-minute warning.
        if nowMin >= co - 10 && nowMin < co {
            let key = "warn|\(today.date)"
            if firedKeys.insert(key).inserted {
                Notifier.shared.send(title: "10 minutes to clock out",
                                     body: "Wrap up, tick your tasks and note what you spent today.", id: key)
            }
        }

        // Full-screen overlay from clock-out time onwards, unless an extension is running.
        if nowMin >= co && !overlayVisible && !today.emergencyClosed {
            if let until = today.overrideUntil, date < until { return }
            showOverlay(simulated: false)
        }
    }

    // MARK: Tasks

    func tasks(for record: DayRecord, on date: Date) -> [TaskItem] {
        let template = plan.template(for: date)
        var items: [TaskItem] = template.blocks.filter { $0.countsAsTask }.map {
            TaskItem(id: $0.id, title: $0.title, time: $0.timeLabel, isOneOff: false,
                     status: record.taskStatus[$0.id] ?? .pending)
        }
        items += record.oneOffs.map {
            TaskItem(id: $0.id, title: $0.title, time: $0.time, isOneOff: true,
                     status: record.taskStatus[$0.id] ?? .pending)
        }
        return items.sorted { a, b in
            let ma = a.time.flatMap { AppState.minutes(String($0.prefix(5))) } ?? Int.max
            let mb = b.time.flatMap { AppState.minutes(String($0.prefix(5))) } ?? Int.max
            return ma < mb
        }
    }

    /// Uses the record's own date (not `now`) so a save during midnight rollover snapshots the right template.
    var todayTasks: [TaskItem] { tasks(for: today, on: Store.date(fromKey: today.date) ?? now) }

    /// History uses the snapshot saved with the day, falling back to the current plan.
    func historicalTasks(for record: DayRecord) -> [TaskItem] {
        if let snap = record.taskSnapshot { return snap }
        guard let d = Store.date(fromKey: record.date) else { return [] }
        return tasks(for: record, on: d)
    }

    func setStatus(_ status: TaskStatus, for taskID: String) {
        if status == .pending { today.taskStatus.removeValue(forKey: taskID) } else { today.taskStatus[taskID] = status }
        save(force: true)
    }

    func toggleDone(_ task: TaskItem) {
        setStatus(task.status == .done ? .pending : .done, for: task.id)
    }

    func addOneOff(title: String, time: String?, on date: Date) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let t = time.flatMap { AppState.minutes($0) != nil ? $0 : nil }
        let key = Store.dayKey(date)
        if key == today.date {
            today.oneOffs.append(OneOffTask(title: clean, time: t))
            save(force: true)
        } else {
            var record = store.loadOrCreateDay(key)
            record.oneOffs.append(OneOffTask(title: clean, time: t))
            store.saveDay(record)
        }
    }

    func removeOneOff(_ id: String) {
        today.oneOffs.removeAll { $0.id == id }
        today.taskStatus.removeValue(forKey: id)
        save(force: true)
    }

    // MARK: Clock in / out

    var isClockedIn: Bool { today.isClockedIn }

    func clockIn() {
        guard !today.isClockedIn else { return }
        today.sessions.append(WorkSession(start: Date()))
        today.clockedOutAt = nil
        tracker.reset()
        save(force: true)
        if !accessibilityGranted && settings.trackWindowTitles {
            // Not fatal: without it we still record app names, just not window titles.
            NSLog("ClockOut: Accessibility not granted — tracking app names only.")
        }
    }

    /// Saves the day and ends tracking.
    func clockOut() {
        let date = Date()
        if today.isClockedIn { today.sessions[today.sessions.count - 1].end = date }
        today.clockedOutAt = date
        today.answers = draft
        tracker.reset()
        save(force: true)
        hideOverlay()
        requestCoachingIfPossible()
    }

    // MARK: Overrides

    var extensionsLeft: Int { max(0, maxExtensions - today.moreTimeCount) }

    /// "Emergency — I need more time". Returns false if not allowed.
    @discardableResult
    func requestMoreTime(reason: String, minutes: Int) -> Bool {
        let clean = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 10, minutes == 30 || minutes == 60 else { return false }
        if !overlaySimulated && extensionsLeft == 0 { return false }
        today.overrides.append(OverrideEntry(time: Date(), kind: .moreTime, reason: clean,
                                             minutes: minutes, simulated: overlaySimulated))
        if !overlaySimulated && !today.isClockedIn {
            today.sessions.append(WorkSession(start: Date()))
        }
        save(force: true)
        hideOverlay()
        if !overlaySimulated {
            Notifier.shared.send(title: "Extension started",
                                 body: "\(minutes) more minutes. The clock-out screen will come back after that.")
        }
        return true
    }

    /// Hidden Cmd+Shift+Option+Q: closes the overlay for the rest of the day. Logged.
    func emergencyClose() {
        today.overrides.append(OverrideEntry(time: Date(), kind: .emergencyClose,
                                             reason: "Closed with emergency shortcut (Cmd+Shift+Option+Q)",
                                             minutes: 0, simulated: overlaySimulated))
        save(force: true)
        hideOverlay()
    }

    // MARK: Overlay

    func showOverlay(simulated: Bool) {
        guard !overlayVisible else { return }
        overlaySimulated = simulated
        overlayVisible = true
        overlay.show(state: self)
    }

    func hideOverlay() {
        overlay.hide()
        overlayVisible = false
        overlaySimulated = false
    }

    /// Debug: test the 17:00 flow at any time.
    func simulateClockOut() {
        showOverlay(simulated: true)
    }

    // MARK: Stats & feedback

    func stats(for record: DayRecord, tasks: [TaskItem]) -> DayStats {
        DayStats.compute(record: record, tasks: tasks, settings: settings)
    }

    var todayStats: DayStats { stats(for: today, tasks: todayTasks) }

    /// Consecutive previous days that have a record (most recent first). Stops at the first gap.
    func previousDays(before key: String, limit: Int = 14) -> [FeedbackEngine.PastDay] {
        let cacheKey = "\(key)|\(limit)"
        if let cached = pastCache[cacheKey] { return cached }
        let result = loadPreviousDays(before: key, limit: limit)
        pastCache[cacheKey] = result
        return result
    }

    private func loadPreviousDays(before key: String, limit: Int) -> [FeedbackEngine.PastDay] {
        guard var date = Store.date(fromKey: key) else { return [] }
        var out: [FeedbackEngine.PastDay] = []
        for _ in 0..<limit {
            guard let prev = Calendar.current.date(byAdding: .day, value: -1, to: date) else { break }
            date = prev
            guard let rec = store.loadDay(Store.dayKey(prev)) else { break }
            let t = historicalTasks(for: rec)
            out.append(.init(record: rec, tasks: t, stats: stats(for: rec, tasks: t)))
        }
        return out
    }

    func feedbackLines(endOfDay: Bool) -> [String] {
        let t = todayTasks
        return FeedbackEngine.lines(today: today, todayTasks: t, todayStats: stats(for: today, tasks: t),
                                    previousDays: previousDays(before: today.date),
                                    settings: settings, isEndOfDay: endOfDay || today.clockedOutAt != nil)
    }

    // MARK: Claude coaching

    func refreshAPIKeyState() { hasAPIKey = Keychain.readAPIKey() != nil }

    func requestCoachingIfPossible() {
        guard let key = Keychain.readAPIKey() else { return }
        let record = today
        let tasks = todayTasks
        let s = stats(for: record, tasks: tasks)
        let prev = previousDays(before: record.date, limit: 1).first
        let answers = record.answers ?? draft
        let payload = CoachPayload(
            date: record.date,
            tasksDone: s.tasksDone, tasksTotal: s.tasksTotal, tasksSkipped: s.tasksSkipped,
            focusAppMinutes: Int(s.focusSeconds / 60),
            focusAppMinutesPreviousDay: prev.map { Int($0.stats.focusSeconds / 60) },
            productiveMinutes: Int(s.productive / 60),
            neutralMinutes: Int(s.neutral / 60),
            distractingMinutes: Int(s.distracting / 60),
            clockInTime: record.firstClockIn.map { Format.time.string(from: $0) },
            clockOutTime: record.clockedOutAt.map { Format.time.string(from: $0) },
            extensionsUsed: record.moreTimeCount,
            moneySpentNaira: answers.moneySpent,
            givenToFamilyNaira: answers.givenToFamily,
            whatIGotDone: answers.accomplished,
            firstTaskTomorrow: answers.firstTaskTomorrow
        )
        coachStatus = "Asking Claude for a coaching note…"
        let dayKey = record.date
        Task {
            do {
                let note = try await ClaudeCoach.coachingNote(apiKey: key, payload: payload)
                self.storeCoachNote(note, for: dayKey)
                self.coachStatus = nil
            } catch {
                self.coachStatus = error.localizedDescription
            }
        }
    }

    private func storeCoachNote(_ note: String, for key: String) {
        if key == today.date {
            today.coachNote = note
            save(force: true)
        } else if var rec = store.loadDay(key) {
            rec.coachNote = note
            store.saveDay(rec)
        }
    }

    // MARK: History

    func record(for key: String) -> DayRecord? {
        key == today.date ? today : store.loadDay(key)
    }

    // MARK: Persistence

    func save(force: Bool = false) {
        guard force || dirty else { return }
        today.taskSnapshot = todayTasks
        store.saveDay(today)
        dirty = false
        lastSave = Date()
        objectWillChange.send()
    }

    func updateDraft(_ d: ClockOutAnswers) {
        draft = d
    }
}
