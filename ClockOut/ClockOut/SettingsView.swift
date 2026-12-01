import AppKit
import SwiftUI

/// A plain NSWindow hosting the settings view (more reliable than SwiftUI scenes in a menu-bar-only app).
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(state: AppState) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Clock Out Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView().environmentObject(state))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @State private var loginEnabled = LoginItem.isEnabled
    @State private var loginError: String?
    @State private var apiKeyInput = ""
    @State private var apiMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                general
                permissions
                categories
                coaching
                data
                debug
            }
            .padding(20)
        }
        .frame(minWidth: 560, minHeight: 500)
        .background(Theme.background)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    // MARK: General

    private var general: some View {
        Card(title: "General") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Launch Clock Out at login", isOn: Binding(
                    get: { loginEnabled },
                    set: { newValue in
                        loginError = LoginItem.set(newValue)
                        loginEnabled = LoginItem.isEnabled
                    }))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                Toggle("Gentle notification at the start of each block", isOn: $state.settings.blockNotifications)
                Toggle("Record window titles (needs Accessibility)", isOn: $state.settings.trackWindowTitles)
                HStack {
                    Text("Ignore time when idle for more than")
                    Stepper("\(Int(state.settings.idleThresholdMinutes)) min",
                            value: $state.settings.idleThresholdMinutes, in: 1...30, step: 1)
                        .fixedSize()
                }
                HStack {
                    Text("Focus app (shown as hours per day)")
                    TextField("DaVinci Resolve", text: $state.settings.focusAppName)
                        .textFieldStyle(.roundedBorder).frame(width: 200)
                }
            }
        }
    }

    // MARK: Permissions

    private var permissions: some View {
        Card(title: "Permissions") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: state.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(state.accessibilityGranted ? Theme.accent : .secondary)
                    Text(state.accessibilityGranted ? "Accessibility: granted" : "Accessibility: not granted")
                    Spacer()
                    if !state.accessibilityGranted {
                        Button("Grant…") { ActivityTracker.requestAccessibility() }
                    }
                    Button("Open System Settings") { ActivityTracker.openAccessibilitySettings() }
                }
                Text("Used only to read the title of the window in front, so a browser tab on Fiverr can count as productive and YouTube as distracting. No screenshots, no screen recording. Without it, Clock Out still records app names.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Send a test notification") {
                        Notifier.shared.send(title: "Clock Out", body: "Notifications are working.")
                    }
                    Button("Notification settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
        }
    }

    // MARK: Categories

    private var categories: some View {
        Card(title: "App categories", trailing: "first match wins") {
            VStack(alignment: .leading, spacing: 8) {
                Text("A rule matches when the app name contains the first text AND the window title contains the second. Leave either blank to match anything. Browser sites are matched by window title.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("App name contains").frame(width: 150, alignment: .leading)
                    Text("Window title contains").frame(width: 150, alignment: .leading)
                    Text("Category")
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)

                ForEach($state.settings.rules) { $rule in
                    HStack(spacing: 6) {
                        TextField("any app", text: $rule.appContains).textFieldStyle(.roundedBorder).frame(width: 150)
                        TextField("any title", text: $rule.titleContains).textFieldStyle(.roundedBorder).frame(width: 150)
                        Picker("", selection: $rule.category) {
                            ForEach(AppCategory.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden().frame(width: 120)
                        Button { move(rule.id, by: -1) } label: { Image(systemName: "arrow.up") }
                            .buttonStyle(.borderless).help("Move up")
                        Button { move(rule.id, by: 1) } label: { Image(systemName: "arrow.down") }
                            .buttonStyle(.borderless).help("Move down")
                        Button { state.settings.rules.removeAll { $0.id == rule.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help("Delete rule")
                    }
                }
                HStack {
                    Button {
                        state.settings.rules.append(CategoryRule(appContains: "", titleContains: "", category: .productive))
                    } label: { Label("Add rule", systemImage: "plus") }
                    Spacer()
                    Button("Reset to defaults") { state.settings.rules = AppSettings.defaultRules }
                }
            }
        }
    }

    private func move(_ id: String, by delta: Int) {
        guard let i = state.settings.rules.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard state.settings.rules.indices.contains(j) else { return }
        state.settings.rules.swapAt(i, j)
    }

    // MARK: Claude

    private var coaching: some View {
        Card(title: "Optional: Claude coaching note") {
            VStack(alignment: .leading, spacing: 10) {
                Text("If you add an Anthropic API key, Clock Out sends only the day's numbers (task counts, minutes per category, clock times, money) and your typed clock-out answers to Claude at clock-out, and shows a 3-sentence coaching note. Window titles, app names and task names are never sent. Without a key, the built-in feedback is used.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Image(systemName: state.hasAPIKey ? "key.fill" : "key")
                        .foregroundStyle(state.hasAPIKey ? Theme.accent : .secondary)
                    Text(state.hasAPIKey ? "Key saved in your Keychain" : "No key saved")
                }
                HStack {
                    SecureField("sk-ant-…", text: $apiKeyInput).textFieldStyle(.roundedBorder)
                    Button("Save to Keychain") {
                        let key = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !key.isEmpty else { return }
                        apiMessage = Keychain.saveAPIKey(key) ? "Saved." : "Couldn't save to the Keychain."
                        apiKeyInput = ""
                        state.refreshAPIKeyState()
                    }
                    if state.hasAPIKey {
                        Button("Remove", role: .destructive) {
                            Keychain.deleteAPIKey()
                            apiMessage = "Removed."
                            state.refreshAPIKeyState()
                        }
                    }
                }
                HStack {
                    Button("Get a note for today now") { state.requestCoachingIfPossible() }
                        .disabled(!state.hasAPIKey)
                    if let apiMessage { Text(apiMessage).font(.caption).foregroundStyle(.secondary) }
                    if let status = state.coachStatus { Text(status).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    // MARK: Data

    private var data: some View {
        Card(title: "Your data") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Everything is stored on this Mac in \(Store.shared.directory.path). No cloud, no accounts.")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let err = state.planError { Text(err).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button("Edit plan.json") { NSWorkspace.shared.open(Store.shared.planURL) }
                    Button("Reload plan") { state.reloadPlan() }
                    Button("Show data folder") { NSWorkspace.shared.activateFileViewerSelecting([Store.shared.planURL]) }
                }
            }
        }
    }

    // MARK: Debug

    private var debug: some View {
        Card(title: "Testing") {
            VStack(alignment: .leading, spacing: 8) {
                Button("Simulate clock-out (show the 17:00 screen now)") { state.simulateClockOut() }
                Text("In simulation, extensions don't count toward your daily limit and are tagged \"simulated\". The Clock out button really clocks you out, so you can test saving (clock in again afterwards). Emergency close: Cmd+Shift+Option+Q.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
