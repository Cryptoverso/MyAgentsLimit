import Testing
import Foundation

@Suite("SessionHistoryService multi-agent scopes")
struct SessionHistoryServiceScopeTests {

    private func makeHome() throws -> String {
        let home = NSTemporaryDirectory() + "history-scope-" + UUID().uuidString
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

    // MARK: - Claude scoping

    @Test("claude scope limits the scan to the given config dirs; .all aggregates them")
    func claudeScoping() async throws {
        let home = try makeHome()
        let dirA = home + "/.claude"
        let dirB = home + "/.claude-secondary"
        let now = iso(Date())
        try write("""
        {"timestamp":"\(now)","message":{"model":"claude-opus-4-5","usage":{"input_tokens":100,"output_tokens":10}}}
        """, at: dirA + "/projects/-tmp-proj/s1.jsonl")
        try write("""
        {"timestamp":"\(now)","message":{"model":"claude-sonnet-4-5","usage":{"input_tokens":200,"output_tokens":20}}}
        """, at: dirB + "/projects/-tmp-proj/s2.jsonl")

        let service = SessionHistoryService(homeDirectory: home)

        let scoped = try await service.loadHistory(range: .twentyFourHours, scope: .claude(configDirs: [dirB]))
        #expect(scoped.reduce(0) { $0 + $1.totalActive } == 220)
        #expect(Set(scoped.flatMap { $0.tokensByModel.keys }) == [.sonnet])

        let all = try await service.loadHistory(
            range: .twentyFourHours,
            scope: .all(claudeConfigDirs: [dirA, dirB])
        )
        #expect(all.reduce(0) { $0 + $1.totalActive } == 330)
        #expect(all.reduce(0) { $0 + $1.sessionsCount } == 2)
    }

    // MARK: - Codex

    @Test("codex scope buckets cumulative token_count deltas into the later event's hour")
    func codexBucketing() async throws {
        let home = try makeHome()
        let dir = home + "/.codex/sessions/2026/07/26"
        // Two events two hours apart -> two distinct hour buckets.
        let t1 = Date().addingTimeInterval(-3 * 3600)
        let t2 = Date().addingTimeInterval(-1 * 3600)
        try write("""
        {"timestamp":"\(iso(t1))","type":"turn_context","payload":{"model":"gpt-5.3-codex","cwd":"/tmp/proj"}}
        {"timestamp":"\(iso(t1))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"output_tokens":200}}}}
        {"timestamp":"\(iso(t2))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1500,"output_tokens":260}}}}
        """, at: dir + "/rollout-abc.jsonl")

        let buckets = try await SessionHistoryService(homeDirectory: home)
            .loadHistory(range: .twentyFourHours, scope: .codex)

        #expect(buckets.count == 2)
        let first = buckets[0]
        let second = buckets[1]
        // First event counts in full; second bucket gets only the delta.
        #expect(first.inputTokens == 1000)
        #expect(first.outputTokens == 200)
        #expect(second.inputTokens == 500)
        #expect(second.outputTokens == 60)
        // Model from turn_context lands in .other; project is its cwd.
        #expect(first.tokensByModel[.other] == 1200)
        #expect(first.tokensByProject["/tmp/proj"] == 1200)
        #expect(second.tokensByModel[.other] == 560)
        // One rollout file == one session, attributed to the earliest bucket.
        #expect(first.sessionsCount == 1)
        #expect(second.sessionsCount == 0)
    }

    // MARK: - Kimi

    @Test("kimi scope buckets usage.record lines with cache split and workspace project")
    func kimiBucketing() async throws {
        let home = try makeHome()
        let wire = home + "/.kimi-code/sessions/wd_tmp_proj-a1b2c3d4/session_1/agents/main/wire.jsonl"
        let nowMs = Date().timeIntervalSince1970 * 1000
        try write("""
        {"type":"usage.record","model":"kimi-code/k3","usage":{"inputOther":100,"inputCacheRead":40,"inputCacheCreation":10,"output":5},"time":\(nowMs)}
        {"type":"usage.record","model":"kimi-code/k3","usage":{"inputOther":20,"output":3},"time":\(nowMs)}
        {"type":"other","usage":{"inputOther":1,"output":1},"time":\(nowMs)}
        """, at: wire)

        let buckets = try await SessionHistoryService(homeDirectory: home)
            .loadHistory(range: .twentyFourHours, scope: .kimi)

        #expect(buckets.count == 1)
        let bucket = buckets[0]
        #expect(bucket.inputTokens == 120)
        #expect(bucket.outputTokens == 8)
        #expect(bucket.cacheReadTokens == 40)
        #expect(bucket.cacheCreateTokens == 10)
        // Active tokens exclude the cache counters.
        #expect(bucket.tokensByModel[.other] == 128)
        // Workspace dir name minus the trailing hash.
        #expect(bucket.tokensByProject["wd_tmp_proj"] == 128)
        #expect(bucket.sessionsCount == 1)
    }
}

@Suite("HistoryStore account routing")
@MainActor
struct HistoryStoreAccountTests {

    private func makeStore(
        profiles: [ClausonaProfile]
    ) -> (store: HistoryStore, service: MockSessionHistoryService) {
        let service = MockSessionHistoryService()
        let reader = MockClausonaRegistryReader()
        reader._profiles = profiles
        let store = HistoryStore(service: service, clausonaReader: reader)
        return (store, service)
    }

    private func waitForLoad(_ store: HistoryStore) async {
        for _ in 0..<50 where !store.hasLoadedOnce {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("nil account aggregates every provider across all clausona config dirs")
    func allAccounts() async {
        let (store, service) = makeStore(profiles: [
            ClausonaProfile(name: "Principal", configDir: "/h/.claude", email: nil, isPrimary: true),
            ClausonaProfile(name: "secondary", configDir: "/h/.claude-secondary", email: nil, isPrimary: false),
        ])
        store.reload()
        await waitForLoad(store)
        #expect(store.accountID == nil)
        #expect(service.lastScope == .all(claudeConfigDirs: ["/h/.claude", "/h/.claude-secondary"]))
    }

    @Test("clausona profile name scopes to that profile's config dir only")
    func clausonaScope() async {
        let (store, service) = makeStore(profiles: [
            ClausonaProfile(name: "Principal", configDir: "/h/.claude", email: nil, isPrimary: true),
            ClausonaProfile(name: "secondary", configDir: "/h/.claude-secondary", email: nil, isPrimary: false),
        ])
        store.setAccount("secondary")
        await waitForLoad(store)
        #expect(store.accountID == "secondary")
        #expect(service.lastScope == .claude(configDirs: ["/h/.claude-secondary"]))
    }

    @Test("namespaced ids route to codex / kimi logs only")
    func agentScopes() async {
        let (store, service) = makeStore(profiles: [])

        store.setAccount("codex:default")
        await waitForLoad(store)
        #expect(service.lastScope == .codex)

        let callsBefore = service.loadCallCount
        store.setAccount("kimi:default")
        for _ in 0..<50 where service.loadCallCount == callsBefore {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(service.lastScope == .kimi)
    }

    @Test("setAccount back to nil returns to the aggregated scope")
    func backToAll() async {
        let (store, service) = makeStore(profiles: [])
        store.setAccount("codex:default")
        await waitForLoad(store)

        let callsBefore = service.loadCallCount
        store.setAccount(nil)
        for _ in 0..<50 where service.loadCallCount == callsBefore {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.accountID == nil)
        #expect(service.lastScope == .all(claudeConfigDirs: []))
    }
}
