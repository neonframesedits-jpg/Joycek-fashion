import AppKit
import Foundation
import Security
import ServiceManagement
import UserNotifications

// MARK: - Notifications

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    func setUp() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func send(title: String, body: String, id: String = UUID().uuidString) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // Show banners even while Clock Out is the active app.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

// MARK: - Keychain (Anthropic API key)

enum Keychain {
    private static let service = "ClockOut"
    private static let account = "anthropic-api-key"

    static func readAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    @discardableResult
    static func saveAPIKey(_ key: String) -> Bool {
        deleteAPIKey()
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(key.utf8),
        ]
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    static func deleteAPIKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Launch at login

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns an error message, or nil on success.
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return "Couldn't change the login item: \(error.localizedDescription). Try moving Clock Out.app to /Applications first."
        }
    }
}

// MARK: - Claude coaching (optional)

/// Sends ONLY the day's numbers and the typed clock-out answers. Never window titles, app names or task titles.
struct CoachPayload: Encodable {
    var date: String
    var tasksDone: Int
    var tasksTotal: Int
    var tasksSkipped: Int
    var focusAppMinutes: Int
    var focusAppMinutesPreviousDay: Int?
    var productiveMinutes: Int
    var neutralMinutes: Int
    var distractingMinutes: Int
    var clockInTime: String?
    var clockOutTime: String?
    var extensionsUsed: Int
    var moneySpentNaira: Double
    var givenToFamilyNaira: Double
    var whatIGotDone: String
    var firstTaskTomorrow: String
}

enum ClaudeCoach {
    enum CoachError: LocalizedError {
        case http(Int, String)
        case refused
        case empty
        var errorDescription: String? {
            switch self {
            case .http(let code, let body): return "Claude API error \(code): \(body.prefix(200))"
            case .refused: return "Claude declined to write a note for this day."
            case .empty: return "Claude returned an empty note."
            }
        }
    }

    static func coachingNote(apiKey: String, payload: CoachPayload) async throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let dayJSON = String(data: try encoder.encode(payload), encoding: .utf8) ?? "{}"

        let system = """
        You are a warm, honest productivity coach for a freelance video editor who works \
        from a daily plan (deep work editing in DaVinci Resolve, a growth block for Fiverr/job bids/outreach, \
        and a 17:00 clock-out). Write exactly three sentences: one noticing something that went well, one \
        honest observation from the numbers, one concrete suggestion for tomorrow. Encouraging, never guilt-tripping. \
        Plain text only, no lists, no headings. Money is in Nigerian naira.
        """

        let body: [String: Any] = [
            "model": "claude-opus-5-5",
            "max_tokens": 4000,
            "output_config": ["effort": "low"],
            "fallbacks": "default",
            "system": system,
            "messages": [
                ["role": "user", "content": "Here is my day as JSON:\n\(dayJSON)"],
            ],
        ]

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw CoachError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CoachError.empty }
        if (json["stop_reason"] as? String) == "refusal" { throw CoachError.refused }
        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw CoachError.empty }
        return text
    }
}

// MARK: - CSV

enum CSV {
    static func escape(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") || s.contains("\n") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    static func row(_ fields: [String]) -> String { fields.map(escape).joined(separator: ",") }
}
