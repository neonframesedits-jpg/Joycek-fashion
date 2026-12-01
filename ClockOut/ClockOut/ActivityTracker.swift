import AppKit
import ApplicationServices
import CoreGraphics

/// Samples the frontmost app (and its window title, if Accessibility is granted) every few seconds.
/// It never captures the screen — only the app's name and the focused window's title text.
@MainActor
final class ActivityTracker {
    private var lastSample: Date?
    private var idleTrimmed = false
    private let ownBundleID = Bundle.main.bundleIdentifier

    /// Apps that mean "nobody is really working" (lock screen, screensaver).
    private let ignoredBundleIDs: Set<String> = [
        "com.apple.loginwindow",
        "com.apple.ScreenSaver.Engine",
    ]

    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that sends the user to System Settings › Privacy & Security › Accessibility.
    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Seconds since the last keyboard/mouse/trackpad event.
    static func idleSeconds() -> TimeInterval {
        guard let anyInput = CGEventType(rawValue: UInt32.max) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    func reset() {
        lastSample = nil
        idleTrimmed = false
    }

    func sample(now: Date, interval: TimeInterval, settings: AppSettings, record: inout DayRecord) {
        let idle = ActivityTracker.idleSeconds()
        let threshold = settings.idleThresholdMinutes * 60

        if idle > threshold {
            // Remove the idle stretch that was already credited before we noticed.
            if !idleTrimmed {
                trim(record: &record, after: now.addingTimeInterval(-idle))
                idleTrimmed = true
            }
            lastSample = nil
            return
        }
        idleTrimmed = false

        guard let app = NSWorkspace.shared.frontmostApplication else { lastSample = nil; return }
        let bundleID = app.bundleIdentifier
        if let bundleID, bundleID == ownBundleID || ignoredBundleIDs.contains(bundleID) {
            lastSample = nil
            return
        }

        let name = app.localizedName ?? bundleID ?? "Unknown"
        var title: String? = nil
        if settings.trackWindowTitles && ActivityTracker.accessibilityGranted {
            title = ActivityTracker.focusedWindowTitle(pid: app.processIdentifier)
        }

        defer { lastSample = now }
        // Only credit time if the previous sample was recent (not across sleep or a long gap).
        guard let last = lastSample, now.timeIntervalSince(last) <= interval * 3 else { return }

        if var seg = record.segments.last,
           seg.app == name, seg.title == title,
           abs(seg.end.timeIntervalSince(last)) < 1 {
            seg.end = now
            record.segments[record.segments.count - 1] = seg
        } else {
            record.segments.append(UsageSegment(start: last, end: now, app: name, bundleID: bundleID, title: title))
        }
    }

    private func trim(record: inout DayRecord, after cutoff: Date) {
        while let seg = record.segments.last, seg.end > cutoff {
            if seg.start >= cutoff {
                record.segments.removeLast()
            } else {
                record.segments[record.segments.count - 1].end = cutoff
                break
            }
        }
    }

    /// Reads the focused window's title through the Accessibility API. Returns nil if unavailable.
    static func focusedWindowTitle(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        var windowRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowRef) == .success,
              let windowRef,
              CFGetTypeID(windowRef) == AXUIElementGetTypeID() else { return nil }
        let window = windowRef as! AXUIElement
        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef) == .success,
              let title = titleRef as? String else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
