import Foundation

/// JSONL aggregator backing the History view. Scans the local session logs of
/// every supported agent CLI and buckets them into the same `HistoryBucket`
/// shape:
///
/// - Claude Code: `<configDir>/projects/**/*.jsonl` - assistant events with
///   `message.usage` + ISO `timestamp`. One config dir per clausona profile.
/// - Codex: `~/.codex/sessions/**/rollout-*.jsonl` - `token_count` events
///   carry CUMULATIVE `total_token_usage`, so each bucket gets the delta
///   between consecutive events. Model/project from `turn_context`.
/// - Kimi: `~/.kimi-code/sessions/**/wire.jsonl` - per-turn `usage.record`
///   lines with epoch-ms `time`.
///
/// Designed to scale to hundreds of session files without freezing the UI:
/// - mtime filter -> only scan files that could possibly contain data in the
///   requested range
/// - per-file persisted cache keyed by path + mtime -> repeated opens after
///   the first cold scan re-use the previous result and only re-parse the
///   handful of files that changed since
/// - line streaming via `enumerateLines` + cheap `contains` pre-filters ->
///   JSON parse only the lines that actually carry token usage
/// - TaskGroup with concurrency cap -> uses cores without saturating
/// - cooperative cancellation via `Task.checkCancellation()`
final class SessionHistoryService: SessionHistoryServiceProtocol {

    /// Cache file path. Same dir as the shared usage file so it's easy
    /// to nuke during dev. Falls back to `NSHomeDirectory()` when the
    /// user domain isn't fully resolved (some CI / sandboxed envs).
    private static var cacheURL: URL {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return support
            .appendingPathComponent("com.myagentslimit.shared", isDirectory: true)
            .appendingPathComponent("history-cache.json")
    }

    /// Real home dir, not the sandbox container -> resolved via `getpwuid`
    /// (same trick used in `SharedFileService` for the widget). Injectable
    /// so tests can point the scanner at a fixture tree.
    private let homeDirectory: String

    init(homeDirectory: String? = nil) {
        if let homeDirectory {
            self.homeDirectory = homeDirectory
        } else if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            self.homeDirectory = String(cString: dir)
        } else {
            self.homeDirectory = NSHomeDirectory()
        }
    }

    /// 4 files in parallel keeps the work tight without saturating the IO
    /// queue or starving the rest of the app of cores.
    private static let concurrencyCap = 4

    /// The three local log formats the aggregator understands.
    private enum Source {
        case claude, codex, kimi
    }

    // MARK: - Public

    func loadHistory(range: HistoryRange, scope: HistoryScope) async throws -> [HistoryBucket] {
        try await loadAggregates(
            rangeStart: Date().addingTimeInterval(-range.seconds),
            bucketing: range,
            scope: scope
        )
    }

    func loadPreviousPeriodActiveTokens(range: HistoryRange, scope: HistoryScope) async throws -> Int {
        let now = Date()
        let currentStart = now.addingTimeInterval(-range.seconds)
        let previousStart = currentStart.addingTimeInterval(-range.seconds)
        let buckets = try await loadAggregates(
            rangeStart: previousStart,
            rangeEnd: currentStart,
            bucketing: range,
            scope: scope
        )
        return buckets.reduce(0) { $0 + $1.totalActive }
    }

    // MARK: - Aggregation pipeline

    private func loadAggregates(
        rangeStart: Date,
        rangeEnd: Date = Date(),
        bucketing: HistoryRange,
        scope: HistoryScope
    ) async throws -> [HistoryBucket] {
        // 1. List candidate files via FileManager + mtime filter.
        let files = candidateFiles(rangeStart: rangeStart, scope: scope)
        try Task.checkCancellation()

        // 2. Load existing cache off the main queue (small JSON, cheap).
        var cache = Self.loadCache()

        // 3. Parse each candidate file in a TaskGroup, hitting the cache when
        //    mtime matches. We collect cache entries so we can persist them
        //    back at the end of the run.
        var newEntries: [String: HistoryFileCacheEntry] = [:]
        try await withThrowingTaskGroup(of: HistoryFileCacheEntry?.self) { group in
            var inFlight = 0
            var iterator = files.makeIterator()

            // Prime the pump up to the concurrency cap.
            while inFlight < Self.concurrencyCap, let file = iterator.next() {
                group.addTask { try await Self.parseOrReuse(url: file.url, source: file.source, cache: cache) }
                inFlight += 1
            }

            while let result = try await group.next() {
                inFlight -= 1
                if let entry = result {
                    newEntries[entry.path] = entry
                }
                if let file = iterator.next() {
                    group.addTask { try await Self.parseOrReuse(url: file.url, source: file.source, cache: cache) }
                    inFlight += 1
                }
                try Task.checkCancellation()
            }
        }

        // 4. Merge new entries back into the cache and persist if anything
        //    changed.
        cache.entries = newEntries
        Self.saveCache(cache)

        // 5. Aggregate across files into the requested bucketing.
        return Self.aggregate(
            entries: Array(newEntries.values),
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            bucketing: bucketing
        )
    }

    // MARK: - File discovery

    /// Claude config dirs to scan for the scope. An explicit empty list falls
    /// back to the primary `~/.claude` so account-less callers keep the
    /// original single-account behaviour.
    private func claudeRoots(_ configDirs: [String]) -> [(url: URL, source: Source)] {
        let dirs = configDirs.isEmpty ? [homeDirectory + "/.claude"] : configDirs
        return dirs.map {
            (URL(fileURLWithPath: $0).appendingPathComponent("projects", isDirectory: true), .claude)
        }
    }

    private func candidateFiles(rangeStart: Date, scope: HistoryScope) -> [(url: URL, source: Source)] {
        var roots: [(url: URL, source: Source)] = []
        switch scope {
        case .all(let claudeConfigDirs):
            roots += claudeRoots(claudeConfigDirs)
            roots.append((URL(fileURLWithPath: homeDirectory + "/.codex/sessions"), .codex))
            roots.append((URL(fileURLWithPath: homeDirectory + "/.kimi-code/sessions"), .kimi))
        case .claude(let configDirs):
            roots += claudeRoots(configDirs)
        case .codex:
            roots.append((URL(fileURLWithPath: homeDirectory + "/.codex/sessions"), .codex))
        case .kimi:
            roots.append((URL(fileURLWithPath: homeDirectory + "/.kimi-code/sessions"), .kimi))
        }

        let fm = FileManager.default
        var results: [(url: URL, source: Source)] = []

        for (root, source) in roots {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for case let url as URL in enumerator {
                guard url.pathExtension == "jsonl" else { continue }
                // Source-specific file filters: Codex usage lives in rollout
                // files, Kimi usage in wire logs.
                switch source {
                case .claude: break
                case .codex:
                    guard url.lastPathComponent.hasPrefix("rollout-") else { continue }
                case .kimi:
                    guard url.lastPathComponent == "wire.jsonl" else { continue }
                }
                let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
                guard attrs?.isRegularFile == true else { continue }
                // mtime filter: a file with mtime older than rangeStart cannot
                // possibly contain events relevant to the requested window. Skip.
                if let mtime = attrs?.contentModificationDate, mtime < rangeStart {
                    continue
                }
                results.append((url, source))
            }
        }
        return results
    }

    // MARK: - Per-file parsing

    private static func parseOrReuse(
        url: URL,
        source: Source,
        cache: HistoryCache
    ) async throws -> HistoryFileCacheEntry? {
        try Task.checkCancellation()

        let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        guard let mtime = attrs?.contentModificationDate else { return nil }

        // Cache hit: same mtime -> reuse without touching disk.
        if let cached = cache.entries[url.path], cached.mtime == mtime {
            return cached
        }

        // Cache miss: stream the file line by line with the source's parser.
        switch source {
        case .claude: return parseClaude(url: url, mtime: mtime)
        case .codex:  return parseCodex(url: url, mtime: mtime)
        case .kimi:   return parseKimi(url: url, mtime: mtime)
        }
    }

    private static func parseClaude(url: URL, mtime: Date) -> HistoryFileCacheEntry? {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }

        var bucketsByHour: [Date: HistoryBucket] = [:]
        var sessionIds: Set<String> = []

        content.enumerateLines { line, _ in
            // Cheap pre-filter: lines without token usage are ignored. Skips
            // user prompts, tool_use blocks, system messages, etc.
            guard line.contains("input_tokens") else { return }
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return }

            // Timestamp -> bucket date (start of hour).
            guard let tsString = obj["timestamp"] as? String,
                  let date = isoDate(tsString) else { return }
            let bucketDate = startOfHour(date)

            // Session id -> contributes to the distinct count.
            if let sessionId = obj["sessionId"] as? String {
                sessionIds.insert(sessionId)
            }

            // Project path: prefer the per-event `cwd` field. The
            // directory-name decoding fallback is lossy for project paths
            // that contain hyphens (`/` -> `-` collapses `/a/b-c` and
            // `/a/b/c` to the same key).
            let projectPath: String
            if let cwd = obj["cwd"] as? String, !cwd.isEmpty {
                projectPath = cwd
            } else {
                projectPath = decodedProject(from: url)
            }

            // Pull message + usage payload.
            guard let message = obj["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any] else { return }

            let modelString = (message["model"] as? String) ?? ""
            let kind = ModelKind(rawModel: modelString)

            let input = (usage["input_tokens"] as? Int) ?? 0
            let output = (usage["output_tokens"] as? Int) ?? 0
            let cacheRead = (usage["cache_read_input_tokens"] as? Int) ?? 0
            let cacheCreate = (usage["cache_creation_input_tokens"] as? Int) ?? 0
            let active = input + output

            var bucket = bucketsByHour[bucketDate] ?? HistoryBucket(
                date: bucketDate,
                tokensByModel: [:],
                tokensByProject: [:],
                sessionsCount: 0,
                inputTokens: 0,
                outputTokens: 0,
                cacheReadTokens: 0,
                cacheCreateTokens: 0
            )
            bucket.tokensByModel[kind, default: 0] += active
            bucket.tokensByProject[projectPath, default: 0] += active
            bucket.inputTokens += input
            bucket.outputTokens += output
            bucket.cacheReadTokens += cacheRead
            bucket.cacheCreateTokens += cacheCreate
            bucketsByHour[bucketDate] = bucket
        }

        // Each file is a single session. The session-count contribution is 1
        // per *distinct* session id we observed. In practice that's always 1
        // for a JSONL file, but the format technically allows multiple ids
        // (resumes), so count properly.
        let sessions = max(1, sessionIds.count)
        var output = bucketsByHour
        // Distribute the file's session count across its earliest bucket so
        // the daily aggregator can sum without double-counting.
        if let earliest = output.keys.min() {
            output[earliest]?.sessionsCount = sessions
        }

        return HistoryFileCacheEntry(
            path: url.path,
            mtime: mtime,
            buckets: Array(output.values).sorted { $0.date < $1.date },
            sessionIds: Array(sessionIds)
        )
    }

    /// Codex rollouts log CUMULATIVE `token_count` events per session, so a
    /// bucket's usage is the delta between consecutive events (the first
    /// event counts in full). Each delta lands in the later event's hour
    /// bucket. Model/project come from the last `turn_context` seen.
    private static func parseCodex(url: URL, mtime: Date) -> HistoryFileCacheEntry? {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }

        var bucketsByHour: [Date: HistoryBucket] = [:]
        var model = ""
        var project = ""
        var previousInput: Int?
        var previousOutput: Int?

        content.enumerateLines { line, _ in
            if line.contains("\"turn_context\"") {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let payload = obj["payload"] as? [String: Any]
                else { return }
                if let m = payload["model"] as? String, !m.isEmpty { model = m }
                if let cwd = payload["cwd"] as? String, !cwd.isEmpty { project = cwd }
                return
            }
            guard line.contains("token_count"),
                  let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tsString = obj["timestamp"] as? String,
                  let date = isoDate(tsString),
                  let payload = obj["payload"] as? [String: Any],
                  payload["type"] as? String == "token_count",
                  let info = payload["info"] as? [String: Any],
                  let totals = info["total_token_usage"] as? [String: Any]
            else { return }

            let input = (totals["input_tokens"] as? Int) ?? 0
            let output = (totals["output_tokens"] as? Int) ?? 0
            // Cumulative counters: only the increment since the previous
            // event is new usage. `input_tokens` already includes cached
            // input, so there is nothing extra to add.
            let deltaInput = input - (previousInput ?? 0)
            let deltaOutput = output - (previousOutput ?? 0)
            previousInput = input
            previousOutput = output
            guard deltaInput > 0 || deltaOutput > 0 else { return }

            let bucketDate = startOfHour(date)
            let kind = ModelKind(rawModel: model)
            let active = deltaInput + deltaOutput

            var bucket = bucketsByHour[bucketDate] ?? HistoryBucket(
                date: bucketDate,
                tokensByModel: [:],
                tokensByProject: [:],
                sessionsCount: 0,
                inputTokens: 0,
                outputTokens: 0,
                cacheReadTokens: 0,
                cacheCreateTokens: 0
            )
            bucket.tokensByModel[kind, default: 0] += active
            if !project.isEmpty {
                bucket.tokensByProject[project, default: 0] += active
            }
            bucket.inputTokens += deltaInput
            bucket.outputTokens += deltaOutput
            bucketsByHour[bucketDate] = bucket
        }

        // One rollout file == one session, attributed to its earliest bucket
        // so the daily merger can sum without double-counting.
        if let earliest = bucketsByHour.keys.min() {
            bucketsByHour[earliest]?.sessionsCount = 1
        }

        return HistoryFileCacheEntry(
            path: url.path,
            mtime: mtime,
            buckets: Array(bucketsByHour.values).sorted { $0.date < $1.date },
            sessionIds: [url.deletingPathExtension().lastPathComponent]
        )
    }

    /// Kimi logs one `usage.record` line per turn with epoch-ms `time`. Input
    /// is split into uncached (`inputOther`) and cache counters, matching
    /// Claude's bucket semantics (cache counters feed the hit rate, not the
    /// active tokens).
    private static func parseKimi(url: URL, mtime: Date) -> HistoryFileCacheEntry? {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }

        let project = kimiWorkspace(from: url)
        // sessions/<wd>/session_<id>/agents/<agent>/wire.jsonl
        let sessionId = url.deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .lastPathComponent

        var bucketsByHour: [Date: HistoryBucket] = [:]

        content.enumerateLines { line, _ in
            guard line.contains("usage.record"),
                  let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let time = obj["time"] as? Double,
                  let usage = obj["usage"] as? [String: Any]
            else { return }

            let bucketDate = startOfHour(Date(timeIntervalSince1970: time / 1000))
            let kind = ModelKind(rawModel: (obj["model"] as? String) ?? "")

            let input = (usage["inputOther"] as? Int) ?? 0
            let output = (usage["output"] as? Int) ?? 0
            let cacheRead = (usage["inputCacheRead"] as? Int) ?? 0
            let cacheCreate = (usage["inputCacheCreation"] as? Int) ?? 0
            let active = input + output

            var bucket = bucketsByHour[bucketDate] ?? HistoryBucket(
                date: bucketDate,
                tokensByModel: [:],
                tokensByProject: [:],
                sessionsCount: 0,
                inputTokens: 0,
                outputTokens: 0,
                cacheReadTokens: 0,
                cacheCreateTokens: 0
            )
            bucket.tokensByModel[kind, default: 0] += active
            bucket.tokensByProject[project, default: 0] += active
            bucket.inputTokens += input
            bucket.outputTokens += output
            bucket.cacheReadTokens += cacheRead
            bucket.cacheCreateTokens += cacheCreate
            bucketsByHour[bucketDate] = bucket
        }

        // One wire log lives inside a single session dir -> 1 session,
        // attributed to the earliest bucket like the other sources.
        if let earliest = bucketsByHour.keys.min() {
            bucketsByHour[earliest]?.sessionsCount = 1
        }

        return HistoryFileCacheEntry(
            path: url.path,
            mtime: mtime,
            buckets: Array(bucketsByHour.values).sorted { $0.date < $1.date },
            sessionIds: [sessionId]
        )
    }

    // MARK: - Aggregation across files

    private static func aggregate(
        entries: [HistoryFileCacheEntry],
        rangeStart: Date,
        rangeEnd: Date,
        bucketing: HistoryRange
    ) -> [HistoryBucket] {
        var combined: [Date: HistoryBucket] = [:]

        for entry in entries {
            for hourly in entry.buckets {
                guard hourly.date >= rangeStart, hourly.date < rangeEnd else { continue }
                let key = bucketing.isHourly ? hourly.date : startOfDay(hourly.date)
                let existing = combined[key] ?? HistoryBucket(
                    date: key,
                    tokensByModel: [:],
                    tokensByProject: [:],
                    sessionsCount: 0,
                    inputTokens: 0,
                    outputTokens: 0,
                    cacheReadTokens: 0,
                    cacheCreateTokens: 0
                )
                combined[key] = HistoryBucket.merging(existing, hourly, date: key)
            }
        }

        return combined.values.sorted { $0.date < $1.date }
    }

    // MARK: - Cache persistence

    private static func loadCache() -> HistoryCache {
        guard let data = try? Data(contentsOf: cacheURL),
              let cache = try? JSONDecoder().decode(HistoryCache.self, from: data),
              cache.version == HistoryCache.currentVersion
        else {
            return .empty
        }
        return cache
    }

    private static func saveCache(_ cache: HistoryCache) {
        let url = cacheURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: - Date helpers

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

    private static func isoDate(_ s: String) -> Date? {
        isoFractional.date(from: s) ?? isoPlain.date(from: s)
    }

    private static func startOfHour(_ date: Date) -> Date {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour], from: date)
        return Calendar.current.date(from: comps) ?? date
    }

    private static func startOfDay(_ date: Date) -> Date {
        Calendar.current.startOfDay(for: date)
    }

    // MARK: - Project path decode

    /// Claude Code stores sessions under a directory whose name is the project
    /// path with `/` swapped for `-` (e.g. `/Users/foo/repo` becomes
    /// `-Users-foo-repo`). We re-form the path for display by reversing that
    /// substitution. Fallback to the raw directory name if anything fails.
    private static func decodedProject(from fileURL: URL) -> String {
        let dir = fileURL.deletingLastPathComponent().lastPathComponent
        guard dir.hasPrefix("-") else { return dir }
        let withSlashes = "/" + String(dir.dropFirst()).replacingOccurrences(of: "-", with: "/")
        return withSlashes
    }

    /// Workspace label for a Kimi wire log. Path shape:
    /// `sessions/<wd>/session_<id>/agents/<agent>/wire.jsonl` where `<wd>` is
    /// the workspace path munged into a directory name with a trailing short
    /// hash (e.g. `wd_Users_me_repo-a1b2c3d4`). We surface the name minus the
    /// hash.
    private static func kimiWorkspace(from url: URL) -> String {
        let wd = url.deletingLastPathComponent()   // <agent>
            .deletingLastPathComponent()           // agents
            .deletingLastPathComponent()           // session_<id>
            .deletingLastPathComponent()           // <wd>
            .lastPathComponent
        guard let dash = wd.lastIndex(of: "-") else { return wd }
        let suffix = wd[wd.index(after: dash)...]
        guard suffix.count >= 6, suffix.allSatisfy(\.isHexDigit) else { return wd }
        return String(wd[..<dash])
    }
}
