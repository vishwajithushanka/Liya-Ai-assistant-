import Foundation

/// Small key/value store shared by the SwiftUI views and the tunnel controller.
final class Prefs {
    static let shared = Prefs()

    private let defaults = UserDefaults.standard

    var agentURL: String {
        get { defaults.string(forKey: "agent_url") ?? "http://127.0.0.1:8787" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "agent_url") }
    }

    /// Optional `AGENT_TOKEN` when the coordinator runs with auth on.
    var token: String {
        get { defaults.string(forKey: "agent_token") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "agent_token") }
    }

    var nodeId: String {
        get { defaults.string(forKey: "node_id") ?? "auto" }
        set { defaults.set(newValue, forKey: "node_id") }
    }

    var dataSaver: Bool {
        get { defaults.object(forKey: "data_saver") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "data_saver") }
    }

    /// Daily cap in MB. 0 means "no cap".
    var dailyCapMb: Int {
        get { defaults.integer(forKey: "cap_mb") }
        set { defaults.set(newValue, forKey: "cap_mb") }
    }

    /// Paste fallback: a full `wg-quick` config typed/copied by the user.
    var manualConfig: String {
        get { defaults.string(forKey: "manual_config") ?? "" }
        set { defaults.set(newValue, forKey: "manual_config") }
    }

    var lastExitIP: String {
        get { defaults.string(forKey: "exit_ip") ?? "" }
        set { defaults.set(newValue, forKey: "exit_ip") }
    }

    var dayKey: String {
        get { defaults.string(forKey: "usage_day") ?? "" }
        set { defaults.set(newValue, forKey: "usage_day") }
    }

    var todayBytes: Int64 {
        get { Int64(defaults.double(forKey: "usage_bytes")) }
        set { defaults.set(Double(newValue), forKey: "usage_bytes") }
    }

    /// Stable per-install id sent as `x-device-id`; the agent uses it for the data cap.
    var deviceId: String {
        if let existing = defaults.string(forKey: "device_id"), !existing.isEmpty { return existing }
        let fresh = UUID().uuidString
        defaults.set(fresh, forKey: "device_id")
        return fresh
    }

    /// Rolls the counter over at midnight and returns today's total.
    @discardableResult
    func addUsage(_ bytes: Int64) -> Int64 {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        if today != dayKey {
            dayKey = today
            todayBytes = 0
        }
        let total = todayBytes + bytes
        todayBytes = total
        return total
    }
}
