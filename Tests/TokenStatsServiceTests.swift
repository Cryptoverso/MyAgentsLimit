import Testing
import Foundation

@Suite("TokenStatsService")
struct TokenStatsServiceTests {

    private func makeHome() throws -> String {
        let home = NSTemporaryDirectory() + "token-stats-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        return home
    }

    private func write(_ content: String, at path: String) throws {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        try content.write(toFile: path, atomically: true, encoding: .utf8)
    }

    private func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    private var now: Date { Date() }
    private var yesterday: Date { Date().addingTimeInterval(-26 * 3600) }

    // MARK: - Claude

    @Test("claude sums today's assistant usage including cache, keeps last model")
    func claudeStats() throws {
        let home = try makeHome()
        let configDir = home + "/.claude"
        let file = configDir + "/projects/-Users-test-proj/session-1.jsonl"
        try write("""
        {"timestamp":"\(iso(yesterday))","message":{"model":"claude-opus-4-5","usage":{"input_tokens":999,"output_tokens":999}}}
        {"timestamp":"\(iso(now))","message":{"model":"claude-opus-4-5","usage":{"input_tokens":100,"cache_read_input_tokens":50,"cache_creation_input_tokens":25,"output_tokens":10}}}
        {"timestamp":"\(iso(now))","message":{"model":"claude-sonnet-4-5","usage":{"input_tokens":10,"output_tokens":2}}}
        {"timestamp":"\(iso(now))","type":"user","message":{"role":"user","content":"no usage here"}}
        """, at: file)

        let stats = TokenStatsService(homeDirectory: home).claudeStats(configDir: configDir)
        // input: (100+50+25) + 10 = 185 ; output: 10 + 2 = 12 ; yesterday excluded
        #expect(stats?.inputTokens == 185)
        #expect(stats?.outputTokens == 12)
        #expect(stats?.model == "claude-sonnet-4-5")
        #expect(stats?.isFromToday == true)
    }

    @Test("claude returns nil when nothing was logged today")
    func claudeEmpty() throws {
        let home = try makeHome()
        let configDir = home + "/.claude"
        try write("""
        {"timestamp":"\(iso(yesterday))","message":{"model":"claude-opus-4-5","usage":{"input_tokens":5,"output_tokens":5}}}
        """, at: configDir + "/projects/p/s.jsonl")
        // Old content but file touched now -> scanned, yet no today's events.
        #expect(TokenStatsService(homeDirectory: home).claudeStats(configDir: configDir) == nil)
        #expect(TokenStatsService(homeDirectory: home).claudeStats(configDir: home + "/nonexistent") == nil)
    }

    private func append(_ content: String, to path: String) throws {
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(content.utf8))
    }

    private func claudeLine(_ input: Int, _ output: Int) -> String {
        """
        {"timestamp":"\(iso(now))","message":{"model":"claude-opus-4-5","usage":{"input_tokens":\(input),"output_tokens":\(output)}}}

        """
    }

    @Test("repeated calls count appended lines once and start over on a replaced file")
    func claudeIncremental() throws {
        let home = try makeHome()
        let configDir = home + "/.claude"
        let file = configDir + "/projects/p/s.jsonl"
        try write(claudeLine(100, 10), at: file)
        let service = TokenStatsService(homeDirectory: home)

        #expect(service.claudeStats(configDir: configDir)?.inputTokens == 100)
        #expect(service.claudeStats(configDir: configDir)?.inputTokens == 100)

        try append(claudeLine(5, 1), to: file)
        let grown = service.claudeStats(configDir: configDir)
        #expect(grown?.inputTokens == 105)
        #expect(grown?.outputTokens == 11)

        // Atomic write swaps the inode: same path, different file.
        try write(claudeLine(7, 2), at: file)
        #expect(service.claudeStats(configDir: configDir)?.inputTokens == 7)
    }

    // MARK: - Codex

    @Test("codex counts today's delta of cumulative token_count events")
    func codexStats() throws {
        let home = try makeHome()
        let sessions = home + "/.codex/sessions/2026/07/26"
        // Session spanning midnight: only the delta since midnight counts.
        try write("""
        {"timestamp":"\(iso(yesterday))","type":"turn_context","payload":{"model":"gpt-5.3-codex"}}
        {"timestamp":"\(iso(yesterday))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"output_tokens":200}}}}
        {"timestamp":"\(iso(now))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1500,"output_tokens":260}}}}
        """, at: sessions + "/rollout-a.jsonl")
        // Session started today: counts in full.
        try write("""
        {"timestamp":"\(iso(now))","type":"turn_context","payload":{"model":"gpt-5.3-codex"}}
        {"timestamp":"\(iso(now))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"output_tokens":10}}}}
        """, at: sessions + "/rollout-b.jsonl")

        let stats = TokenStatsService(homeDirectory: home).codexStats()
        // input: (1500-1000) + 100 = 600 ; output: (260-200) + 10 = 70
        #expect(stats?.inputTokens == 600)
        #expect(stats?.outputTokens == 70)
        #expect(stats?.model == "gpt-5.3-codex")
    }

    @Test("codex keeps the pre-midnight base across incremental calls")
    func codexIncremental() throws {
        let home = try makeHome()
        let file = home + "/.codex/sessions/2026/07/26/rollout-a.jsonl"
        func event(_ date: Date, _ input: Int, _ output: Int) -> String {
            """
            {"timestamp":"\(iso(date))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\(input),"output_tokens":\(output)}}}}

            """
        }
        try write(event(yesterday, 1000, 200) + event(now, 1500, 260), at: file)
        let service = TokenStatsService(homeDirectory: home)
        #expect(service.codexStats()?.inputTokens == 500)

        try append(event(now, 1800, 300), to: file)
        let stats = service.codexStats()
        #expect(stats?.inputTokens == 800)
        #expect(stats?.outputTokens == 100)
    }

    @Test("codex returns nil without sessions dir")
    func codexEmpty() throws {
        let home = try makeHome()
        #expect(TokenStatsService(homeDirectory: home).codexStats() == nil)
    }

    // MARK: - Kimi

    @Test("kimi sums today's usage.record lines from wire.jsonl only")
    func kimiStats() throws {
        let home = try makeHome()
        let agents = home + "/.kimi-code/sessions/wd_x/session_1/agents/main"
        let nowMs = now.timeIntervalSince1970 * 1000
        let oldMs = yesterday.timeIntervalSince1970 * 1000
        try write("""
        {"type":"usage.record","model":"kimi-code/k3","usage":{"inputOther":999,"output":999},"time":\(oldMs)}
        {"type":"usage.record","model":"kimi-code/k3","usage":{"inputOther":100,"inputCacheRead":40,"inputCacheCreation":10,"output":5},"time":\(nowMs)}
        {"type":"usage.record","model":"kimi-code/k3","usage":{"inputOther":20,"output":3},"time":\(nowMs)}
        {"type":"other","usage":{"inputOther":1,"output":1},"time":\(nowMs)}
        """, at: agents + "/wire.jsonl")
        // A non-wire jsonl must be ignored even if it matches the shape.
        try write("""
        {"type":"usage.record","model":"kimi-code/k3","usage":{"inputOther":7,"output":7},"time":\(nowMs)}
        """, at: agents + "/state.jsonl")

        let stats = TokenStatsService(homeDirectory: home).kimiStats()
        // input: (100+40+10) + 20 = 170 ; output: 5 + 3 = 8
        #expect(stats?.inputTokens == 170)
        #expect(stats?.outputTokens == 8)
        #expect(stats?.model == "kimi-code/k3")
        #expect(stats?.shortModelName == "k3")
    }

    @Test("kimi returns nil without sessions dir")
    func kimiEmpty() throws {
        let home = try makeHome()
        #expect(TokenStatsService(homeDirectory: home).kimiStats() == nil)
    }
}
