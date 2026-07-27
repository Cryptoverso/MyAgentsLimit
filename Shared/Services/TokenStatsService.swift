import Foundation

/// Aggregates per-account token usage from each agent CLI's local session
/// logs (pure file I/O, no network). All three agents already write per-turn
/// token records to disk:
///
/// - Claude Code: `<configDir>/projects/*.jsonl` - assistant events with
///   `message.usage` (`input_tokens`, `cache_*`, `output_tokens`) + ISO
///   `timestamp` + `message.model`.
/// - Codex: `~/.codex/sessions/**/rollout-*.jsonl` - `token_count` events
///   carry CUMULATIVE `total_token_usage` per session, so today's share is
///   the delta between the last event today and the last one before today
///   (sessions spanning midnight stay correct). Model from `turn_context`.
/// - Kimi: `~/.kimi-code/sessions/*/agents/*/wire.jsonl` - `usage.record`
///   lines with per-turn `usage` + epoch-ms `time` + `model`.
///
/// Performance rule (same as SessionHistoryService): only files modified
/// today are streamed, and lines are cheaply pre-filtered with `contains`
/// before any JSON parsing.
final class TokenStatsService: TokenStatsServiceProtocol, @unchecked Sendable {
    private let homeDirectory: String
    private let calendar: Calendar

    init(homeDirectory: String? = nil, calendar: Calendar = .current) {
        if let homeDirectory {
            self.homeDirectory = homeDirectory
        } else if let pw = getpwuid(getuid()) {
            self.homeDirectory = String(cString: pw.pointee.pw_dir)
        } else {
            self.homeDirectory = NSHomeDirectory()
        }
        self.calendar = calendar
    }

    private var startOfToday: Date { calendar.startOfDay(for: Date()) }

    // MARK: - Claude

    func claudeStats(configDir: String) -> AccountTokenStats? {
        let projectsDir = (configDir as NSString).appendingPathComponent("projects")
        let files = jsonlFiles(under: projectsDir, modifiedSince: startOfToday)
        guard !files.isEmpty else { return nil }

        var input = 0
        var output = 0
        var model: String?
        var sawToday = false

        for url in files {
            guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            content.enumerateLines { line, _ in
                guard line.contains("input_tokens"),
                      let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tsString = obj["timestamp"] as? String,
                      let date = Self.isoDate(tsString),
                      date >= self.startOfToday,
                      let message = obj["message"] as? [String: Any],
                      let usage = message["usage"] as? [String: Any]
                else { return }
                sawToday = true
                input += (usage["input_tokens"] as? Int) ?? 0
                input += (usage["cache_read_input_tokens"] as? Int) ?? 0
                input += (usage["cache_creation_input_tokens"] as? Int) ?? 0
                output += (usage["output_tokens"] as? Int) ?? 0
                if let m = message["model"] as? String, !m.isEmpty { model = m }
            }
        }
        guard sawToday else { return nil }
        return AccountTokenStats(model: model, inputTokens: input, outputTokens: output, dayStart: startOfToday)
    }

    // MARK: - Codex

    func codexStats() -> AccountTokenStats? {
        let sessionsDir = (homeDirectory as NSString).appendingPathComponent(".codex/sessions")
        let files = jsonlFiles(under: sessionsDir, modifiedSince: startOfToday)
        guard !files.isEmpty else { return nil }

        var input = 0
        var output = 0
        var model: String?
        var sawToday = false

        for url in files {
            guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            // Cumulative totals: last event before today vs. last event today.
            var beforeInput = 0, beforeOutput = 0
            var todayInput = 0, todayOutput = 0
            var hasBefore = false, hasToday = false

            content.enumerateLines { line, _ in
                if line.contains("\"turn_context\""),
                   let data = line.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let payload = obj["payload"] as? [String: Any],
                   let m = payload["model"] as? String, !m.isEmpty {
                    model = m
                    return
                }
                guard line.contains("token_count"),
                      let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tsString = obj["timestamp"] as? String,
                      let date = Self.isoDate(tsString),
                      let payload = obj["payload"] as? [String: Any],
                      let info = payload["info"] as? [String: Any],
                      let totals = info["total_token_usage"] as? [String: Any]
                else { return }
                let i = (totals["input_tokens"] as? Int) ?? 0
                let o = (totals["output_tokens"] as? Int) ?? 0
                if date >= self.startOfToday {
                    todayInput = i; todayOutput = o; hasToday = true
                } else {
                    beforeInput = i; beforeOutput = o; hasBefore = true
                }
            }

            guard hasToday else { continue }
            sawToday = true
            // Sessions that started today count in full; older sessions only
            // contribute the delta accumulated since midnight.
            input += todayInput - (hasBefore ? beforeInput : 0)
            output += todayOutput - (hasBefore ? beforeOutput : 0)
        }
        guard sawToday else { return nil }
        return AccountTokenStats(model: model, inputTokens: input, outputTokens: output, dayStart: startOfToday)
    }

    // MARK: - Kimi

    func kimiStats() -> AccountTokenStats? {
        let sessionsDir = (homeDirectory as NSString).appendingPathComponent(".kimi-code/sessions")
        let files = jsonlFiles(under: sessionsDir, modifiedSince: startOfToday)
            .filter { $0.lastPathComponent == "wire.jsonl" }
        guard !files.isEmpty else { return nil }

        var input = 0
        var output = 0
        var model: String?
        var sawToday = false
        let startMs = startOfToday.timeIntervalSince1970 * 1000

        for url in files {
            guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            content.enumerateLines { line, _ in
                guard line.contains("usage.record"),
                      let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let time = obj["time"] as? Double, time >= startMs,
                      let usage = obj["usage"] as? [String: Any]
                else { return }
                sawToday = true
                input += (usage["inputOther"] as? Int) ?? 0
                input += (usage["inputCacheRead"] as? Int) ?? 0
                input += (usage["inputCacheCreation"] as? Int) ?? 0
                output += (usage["output"] as? Int) ?? 0
                if let m = obj["model"] as? String, !m.isEmpty { model = m }
            }
        }
        guard sawToday else { return nil }
        return AccountTokenStats(model: model, inputTokens: input, outputTokens: output, dayStart: startOfToday)
    }

    // MARK: - Helpers

    /// All `.jsonl` files under `dir` (recursive) modified since `date`.
    /// Directories here are small (per-CLI session logs), so a full walk with
    /// an mtime check is cheap.
    private func jsonlFiles(under dir: String, modifiedSince date: Date) -> [URL] {
        let root = URL(fileURLWithPath: dir)
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var urls: [URL] = []
        for case let url as URL in enumerator {
            guard url.pathExtension == "jsonl",
                  let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let mtime = values.contentModificationDate,
                  mtime >= date
            else { continue }
            urls.append(url)
        }
        return urls
    }

    /// ISO-8601 with or without fractional seconds ("2026-07-26T19:03:44.363Z").
    private static func isoDate(_ string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }
}
