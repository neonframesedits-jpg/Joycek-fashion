import AppKit
import SwiftUI

/// Borderless windows can't become key by default; the overlay needs keyboard input for its text fields.
final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Puts a window above everything (including full-screen apps and the menu bar) on every screen.
@MainActor
final class OverlayController {
    private var windows: [NSWindow] = []
    private var keyMonitor: Any?

    func show(state: AppState) {
        hide()
        let screens = NSScreen.screens
        let mainScreen = NSScreen.main ?? screens.first

        for screen in screens {
            let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless],
                                       backing: .buffered, defer: false)
            window.setFrame(screen.frame, display: true)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            let isMain = (screen == mainScreen)
            let root: AnyView = isMain
                ? AnyView(OverlayView().environmentObject(state))
                : AnyView(OverlayBlockerView())
            window.contentView = NSHostingView(rootView: root)
            window.makeKeyAndOrderFront(nil)
            if isMain { window.makeKey() }
            windows.append(window)
        }

        NSApp.activate(ignoringOtherApps: true)
        // Hide Dock and menu bar and block Cmd+Tab while the overlay is up.
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching]

        // Hidden emergency shortcut: Cmd+Shift+Option+Q.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak state] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let isQ = event.keyCode == 12 || event.charactersIgnoringModifiers?.lowercased() == "q"
            if isQ && flags.contains([.command, .shift, .option]) && !flags.contains(.control) {
                state?.emergencyClose()
                return nil
            }
            return event
        }
    }

    func hide() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        for w in windows { w.orderOut(nil) }
        windows.removeAll()
        NSApp.presentationOptions = []
    }
}

/// Shown on secondary displays.
struct OverlayBlockerView: View {
    var body: some View {
        ZStack {
            Theme.background.opacity(0.97).ignoresSafeArea()
            VStack(spacing: 8) {
                Image(systemName: "moon.stars").font(.system(size: 40)).foregroundStyle(Theme.accent)
                Text("Time to clock out.").font(.system(size: 28, weight: .semibold))
                Text("Finish up on your main screen.").foregroundStyle(.secondary)
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct OverlayView: View {
    @EnvironmentObject var state: AppState
    @State private var showEmergency = false
    @State private var reason = ""
    @State private var minutes = 30

    private var reasonValid: Bool { reason.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10 }

    var body: some View {
        ZStack {
            Theme.background.opacity(0.97).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    tasksSection
                    feedbackSection
                    questionsSection
                    actions
                }
                .padding(36)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Time to clock out.").font(.system(size: 40, weight: .bold))
                Spacer()
                if state.overlaySimulated {
                    Text("SIMULATION").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.accent.opacity(0.2), in: Capsule()).foregroundStyle(Theme.accent)
                }
            }
            Text("It's \(Format.clock(state.now)). Close the loop on today, then rest.")
                .font(.title3).foregroundStyle(.secondary)
        }
    }

    private var tasksSection: some View {
        let tasks = state.todayTasks
        let done = tasks.filter { $0.status == .done }.count
        return Card(title: "Tick what you finished", trailing: "\(done) of \(tasks.count)") {
            VStack(alignment: .leading, spacing: 6) {
                if tasks.isEmpty {
                    Text("No tasks planned today.").foregroundStyle(.secondary)
                }
                ForEach(tasks) { task in
                    TaskRow(task: task, compact: false)
                }
            }
        }
    }

    private var feedbackSection: some View {
        Card(title: "How today went") {
            FeedbackList(lines: state.feedbackLines(endOfDay: true))
        }
    }

    private var questionsSection: some View {
        Card(title: "Shutdown") {
            VStack(alignment: .leading, spacing: 14) {
                LabeledField(label: "What did you get done today?") {
                    TextField("A few words is enough", text: $state.draft.accomplished, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(.roundedBorder)
                }
                LabeledField(label: "What's the first task tomorrow?") {
                    TextField("e.g. Finish the colour grade for the wedding edit", text: $state.draft.firstTaskTomorrow)
                        .textFieldStyle(.roundedBorder)
                }
                HStack(spacing: 16) {
                    LabeledField(label: "Money spent today (₦)") {
                        TextField("0", value: $state.draft.moneySpent, format: .number)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledField(label: "Given to family today (₦)") {
                        TextField("0", value: $state.draft.givenToFamily, format: .number)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                state.clockOut()
            } label: {
                Text("Clock out").font(.title3.bold()).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)

            if state.overlaySimulated || state.extensionsLeft > 0 {
                if showEmergency {
                    emergencyForm
                } else {
                    Button("Emergency — I need more time") { showEmergency = true }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    Text("\(state.extensionsLeft) of \(state.maxExtensions) extensions left today.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("You've used both extensions today, so clocking out is the only option now.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var emergencyForm: some View {
        Card(title: "Emergency — I need more time") {
            VStack(alignment: .leading, spacing: 12) {
                LabeledField(label: "Why do you need more time? (at least 10 characters)") {
                    TextField("e.g. Client deadline moved to tonight", text: $reason)
                        .textFieldStyle(.roundedBorder)
                }
                Picker("Extra time", selection: $minutes) {
                    Text("30 minutes").tag(30)
                    Text("60 minutes").tag(60)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                HStack {
                    Button("Cancel") { showEmergency = false; reason = "" }
                    Button("Start \(minutes)-minute extension") {
                        if state.requestMoreTime(reason: reason, minutes: minutes) {
                            showEmergency = false
                            reason = ""
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(!reasonValid)
                }
                Text("Every extension is logged with its reason and time and shows up in your Week view.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
