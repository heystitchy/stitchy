// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Claude's real plan limits. Claude Code passes them to its status line
/// command (documented at code.claude.com/docs/en/statusline), so Stitchy can be
/// that command: it saves the two percentages and reset times, nothing else,
/// and prints a short line for the terminal. No account access or network.
enum ClaudeLimits {
    static func file(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Library/Application Support/Stitchy/claude-limits.json")
    }

    /// The saved limits. A window that has since reset is dropped rather than shown stale.
    static func load(from url: URL, now: Date = Date()) -> (fiveHour: AIUsageMonitor.Limit?, weekly: AIUsageMonitor.Limit?) {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return (nil, nil) }
        func limit(_ key: String, minutes: Int) -> AIUsageMonitor.Limit? {
            guard let l = json[key] as? [String: Any], let used = (l["used_percentage"] as? NSNumber)?.doubleValue,
                  let reset = (l["resets_at"] as? NSNumber)?.doubleValue, reset > now.timeIntervalSince1970 else { return nil }
            return .init(usedPercent: used, windowMinutes: minutes, resetsAt: Date(timeIntervalSince1970: reset))
        }
        return (limit("five_hour", minutes: 300), limit("seven_day", minutes: 7 * 24 * 60))
    }

    /// Saves the limits in one status line update and returns the line to print.
    static func handle(_ input: Data, saveTo url: URL) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: input) as? [String: Any] else { return "" }
        let limits = (json["rate_limits"] as? [String: Any] ?? [:]).filter { ["five_hour", "seven_day"].contains($0.key) }
        if !limits.isEmpty, let data = try? JSONSerialization.data(withJSONObject: limits) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        func percent(_ value: Any?) -> String? { (value as? NSNumber).map { "\(Int($0.doubleValue.rounded()))%" } }
        return [
            (json["model"] as? [String: Any])?["display_name"] as? String,
            percent((json["context_window"] as? [String: Any])?["used_percentage"]).map { "context \($0)" },
            percent((limits["five_hour"] as? [String: Any])?["used_percentage"]).map { "5h \($0)" },
            percent((limits["seven_day"] as? [String: Any])?["used_percentage"]).map { "week \($0)" },
        ].compactMap { $0 }.joined(separator: " · ")
    }

    /// `Stitchy --agent-status`: Claude Code's status line command.
    static func runIfRequested() -> Bool {
        guard CommandLine.arguments.contains("--agent-status") else { return false }
        print(handle(FileHandle.standardInput.readDataToEndOfFile(), saveTo: file()))
        return true
    }
}
