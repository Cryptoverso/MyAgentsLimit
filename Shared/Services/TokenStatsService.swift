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
/// Performance rule: this runs on every sync tick and the logs of a busy day
/// add up to several GB, so only files modified today are looked at, they are
/// streamed (`JSONLLineReader`), and each call reads just the bytes appended
/// since the previous one.
final class TokenStatsService: TokenStatsServiceProtocol, @unchecked Sendable {
    /// Today's running totals of one log file and where to resume reading it.
    private struct FileProgress {
        var fileNumber: UInt64
        var offset: UInt64 = 0
        var dayStart: Date
        var lastRead = Date.distantPast
        var tally = Tally()
    }

    private struct Tally {
        var input = 0
        var output = 0
        var model: String?
        var sawToday = false
        /// Codex only: cumulative totals of the last event before today.
        var baseInput = 0
        var baseOutput = 0
    }

    private let homeDirectory: String
    private let calendar: Calendar
    private let lock = NSLock()
    private var progress: [String: FileProgress] = [:]   // guarded by `lock`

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
        let dayStart = startOfToday
        let files = jsonlFiles(under: projectsDir, modifiedSince: dayStart)

        return stats(of: files, markers: ["input_tokens"], dayStart: dayStart) { obj, tally in
            guard let tsString = obj["timestamp"] as? String,
                  let date = Self.isoDate(tsString),
                  date >= dayStart,
                  let message = obj["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any]
            else { return }
            tally.sawToday = true
            tally.input += (usage["input_tokens"] as? Int) ?? 0
            tally.input += (usage["cache_read_input_tokens"] as? Int) ?? 0
            tally.input += (usage["cache_creation_input_tokens"] as? Int) ?? 0
            tally.output += (usage["output_tokens"] as? Int) ?? 0
            if let m = message["model"] as? String, !m.isEmpty { tally.model = m }
        }
    }

    // MARK: - Codex

    func codexStats() -> AccountTokenStats? {
        let sessionsDir = (homeDirectory as NSString).appendingPathComponent(".codex/sessions")
        let dayStart = startOfToday
        let files = jsonlFiles(under: sessionsDir, modifiedSince: dayStart)

        // `tally.input/output` hold the latest cumulative totals here; the
        // share accumulated before midnight (`base*`) is subtracted at the end.
        return stats(of: files, markers: ["\"turn_context\"", "token_count"], dayStart: dayStart) { obj, tally in
            guard let payload = obj["payload"] as? [String: Any] else { return }
            if obj["type"] as? String == "turn_context" {
                if let m = payload["model"] as? String, !m.isEmpty { tally.model = m }
                return
            }
            guard let tsString = obj["timestamp"] as? String,
                  let date = Self.isoDate(tsString),
                  let info = payload["info"] as? [String: Any],
                  let totals = info["total_token_usage"] as? [String: Any]
            else { return }
            let input = (totals["input_tokens"] as? Int) ?? 0
            let output = (totals["output_tokens"] as? Int) ?? 0
            if date >= dayStart {
                tally.input = input
                tally.output = output
                tally.sawToday = true
            } else {
                tally.baseInput = input
                tally.baseOutput = output
            }
        }
    }

    // MARK: - Kimi

    func kimiStats() -> AccountTokenStats? {
        let sessionsDir = (homeDirectory as NSString).appendingPathComponent(".kimi-code/sessions")
        let dayStart = startOfToday
        let files = jsonlFiles(under: sessionsDir, modifiedSince: dayStart)
            .filter { $0.lastPathComponent == "wire.jsonl" }
        let startMs = dayStart.timeIntervalSince1970 * 1000

        return stats(of: files, markers: ["usage.record"], dayStart: dayStart) { obj, tally in
            guard let time = obj["time"] as? Double, time >= startMs,
                  let usage = obj["usage"] as? [String: Any]
            else { return }
            tally.sawToday = true
            tally.input += (usage["inputOther"] as? Int) ?? 0
            tally.input += (usage["inputCacheRead"] as? Int) ?? 0
            tally.input += (usage["inputCacheCreation"] as? Int) ?? 0
            tally.output += (usage["output"] as? Int) ?? 0
            if let m = obj["model"] as? String, !m.isEmpty { tally.model = m }
        }
    }

    // MARK: - Incremental reading

    /// Brings every file's tally up to date and adds them up.
    private func stats(
        of files: [URL],
        markers: [String],
        dayStart: Date,
        accumulate: ([String: Any], inout Tally) -> Void
    ) -> AccountTokenStats? {
        lock.lock()
        defer { lock.unlock() }

        var input = 0
        var output = 0
        var model: String?
        var sawToday = false

        for url in files {
            guard var file = resumePoint(for: url, dayStart: dayStart) else { continue }
            let end = JSONLLineReader.read(url, from: file.offset, matching: markers) { line in
                guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
                accumulate(obj, &file.tally)
            }
            // A failed read leaves the stored progress alone, so the next call
            // retries from the same point without counting lines twice.
            guard let end else { continue }
            file.offset = end
            file.lastRead = Date()
            progress[url.path] = file

            guard file.tally.sawToday else { continue }
            if let m = file.tally.model { model = m }
            sawToday = true
            input += file.tally.input - file.tally.baseInput
            output += file.tally.output - file.tally.baseOutput
        }
        guard sawToday else { return nil }
        return AccountTokenStats(model: model, inputTokens: input, outputTokens: output, dayStart: dayStart)
    }

    /// Stored progress when the file only grew since the last read; a fresh
    /// start when it was replaced, truncated or never seen.
    private func resumePoint(for url: URL, dayStart: Date) -> FileProgress? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? UInt64,
              let fileNumber = attrs[.systemFileNumber] as? UInt64
        else { return nil }

        let fresh = FileProgress(fileNumber: fileNumber, dayStart: dayStart)
        guard var known = progress[url.path],
              known.fileNumber == fileNumber,
              known.offset <= size
        else { return fresh }
        if known.dayStart == dayStart { return known }

        // Day changed. Everything read so far predates the new day, so the
        // offset still holds; only the totals start over.
        guard known.lastRead < dayStart else { return fresh }
        known.dayStart = dayStart
        if known.tally.sawToday {
            // Codex counters are cumulative: yesterday's last is today's base.
            known.tally.baseInput = known.tally.input
            known.tally.baseOutput = known.tally.output
        }
        known.tally.sawToday = false
        return known
    }

    // MARK: - Helpers

    /// All `.jsonl` files under `dir` (recursive) modified since `date`.
    /// There are hundreds of files at most, so a full walk with an mtime check
    /// is cheap.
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
        isoFractional.date(from: string) ?? isoPlain.date(from: string)
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
