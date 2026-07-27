import Testing
import Foundation

@Suite("AgentUsageSync", .serialized)
struct AgentUsageSyncTests {

    private func makeService(
        shared: MockSharedFileService,
        discovery: MockAgentDiscovery,
        codexAuth: MockCodexAuthService,
        codexClient: MockCodexAPIClient,
        kimiAuth: MockKimiAuthService,
        kimiClient: MockKimiAPIClient,
        tokenStats: MockTokenStatsService = MockTokenStatsService()
    ) -> ProfileUsageSyncService {
        // Empty fake home -> no clausona registry -> Claude side is a no-op.
        let home = NSTemporaryDirectory() + "agent-sync-" + UUID().uuidString
        return ProfileUsageSyncService(
            registryReader: ClausonaRegistryReader(homeDirectory: home),
            apiClient: MockAPIClient(),
            sharedFileService: shared,
            agentDiscovery: discovery,
            codexAuth: codexAuth,
            codexClient: codexClient,
            kimiAuth: kimiAuth,
            kimiClient: kimiClient,
            tokenStats: tokenStats,
            minSyncInterval: 0
        )
    }

    @Test("syncs discovered codex + kimi accounts into namespaced snapshots")
    func syncsAgents() async {
        let shared = MockSharedFileService()
        let discovery = MockAgentDiscovery()
        discovery._accounts = [
            MonitoredAccount(provider: .codex, id: "codex:default", email: "c@x.com", isPrimary: false),
            MonitoredAccount(provider: .kimi, id: "kimi:default", email: nil, isPrimary: false),
        ]
        let codexAuth = MockCodexAuthService()
        let codexClient = MockCodexAPIClient()
        let kimiAuth = MockKimiAuthService()
        let kimiClient = MockKimiAPIClient()

        let service = makeService(
            shared: shared, discovery: discovery,
            codexAuth: codexAuth, codexClient: codexClient,
            kimiAuth: kimiAuth, kimiClient: kimiClient
        )

        let updated = await service.syncAllProfiles(force: true)
        #expect(updated == true)

        // knownProfiles merged with provider metadata for the widget picker
        #expect(shared.knownProfiles.count == 2)
        #expect(shared.knownProfiles.first(where: { $0.name == "codex:default" })?.agentProvider == .codex)
        #expect(shared.knownProfiles.first(where: { $0.name == "kimi:default" })?.agentProvider == .kimi)

        // snapshots written under the namespaced keys
        #expect(shared.profileUsage(named: "codex:default")?.usage.fiveHour?.utilization == 12)
        #expect(shared.profileUsage(named: "kimi:default")?.usage.sevenDay?.utilization == 24)
        #expect(codexClient.lastAccountID == "account-1")
        #expect(kimiClient.lastAccessToken == "kimi-access")
    }

    @Test("kimi sync caches the membership tier as the account label")
    func kimiCachesMembershipLabel() async {
        KimiAccountLabel.store(membershipLevel: nil)
        defer { KimiAccountLabel.store(membershipLevel: nil) }
        let shared = MockSharedFileService()
        let discovery = MockAgentDiscovery()
        discovery._accounts = [
            MonitoredAccount(provider: .kimi, id: "kimi:default", email: nil, isPrimary: false),
        ]
        let kimiClient = MockKimiAPIClient()
        kimiClient.lastMembershipLevel = "LEVEL_INTERMEDIATE"

        let service = makeService(
            shared: shared, discovery: discovery,
            codexAuth: MockCodexAuthService(), codexClient: MockCodexAPIClient(),
            kimiAuth: MockKimiAuthService(), kimiClient: kimiClient
        )

        _ = await service.syncAllProfiles(force: true)
        #expect(KimiAccountLabel.current() == "Intermediate")
    }

    @Test("collects today's local token stats for discovered agent accounts")
    func collectsTokenStats() async {
        let shared = MockSharedFileService()
        let discovery = MockAgentDiscovery()
        discovery._accounts = [
            MonitoredAccount(provider: .codex, id: "codex:default", email: nil, isPrimary: false),
            MonitoredAccount(provider: .kimi, id: "kimi:default", email: nil, isPrimary: false),
        ]
        let tokenStats = MockTokenStatsService()
        let today = Calendar.current.startOfDay(for: Date())
        tokenStats._codexStats = AccountTokenStats(model: "gpt-5.3-codex", inputTokens: 2000, outputTokens: 100, dayStart: today)
        tokenStats._kimiStats = AccountTokenStats(model: "kimi-code/k3", inputTokens: 1000, outputTokens: 50, dayStart: today)

        let service = makeService(
            shared: shared, discovery: discovery,
            codexAuth: MockCodexAuthService(), codexClient: MockCodexAPIClient(),
            kimiAuth: MockKimiAuthService(), kimiClient: MockKimiAPIClient(),
            tokenStats: tokenStats
        )

        _ = await service.syncAllProfiles(force: true)
        #expect(shared.profileTokenStats(named: "codex:default")?.inputTokens == 2000)
        #expect(shared.profileTokenStats(named: "kimi:default")?.model == "kimi-code/k3")
        // Stats from a previous day are never served to readers.
        let stale = AccountTokenStats(model: nil, inputTokens: 1, outputTokens: 1, dayStart: today.addingTimeInterval(-86400))
        shared.updateProfileTokenStats(profileName: "kimi:default", stats: stale)
        #expect(shared.profileTokenStats(named: "kimi:default") == nil)
    }

    @Test("dead auth session skips the account without failing the others")
    func sessionExpiredSkips() async {
        let shared = MockSharedFileService()
        let discovery = MockAgentDiscovery()
        discovery._accounts = [
            MonitoredAccount(provider: .codex, id: "codex:default", email: nil, isPrimary: false),
            MonitoredAccount(provider: .kimi, id: "kimi:default", email: nil, isPrimary: false),
        ]
        let codexAuth = MockCodexAuthService()
        codexAuth._error = AgentAuthError.sessionExpired
        let codexClient = MockCodexAPIClient()
        let kimiAuth = MockKimiAuthService()
        let kimiClient = MockKimiAPIClient()

        let service = makeService(
            shared: shared, discovery: discovery,
            codexAuth: codexAuth, codexClient: codexClient,
            kimiAuth: kimiAuth, kimiClient: kimiClient
        )

        let updated = await service.syncAllProfiles(force: true)
        #expect(updated == true) // kimi still synced
        #expect(codexClient.fetchUsageCallCount == 0)
        #expect(shared.profileUsage(named: "codex:default") == nil)
        #expect(shared.profileUsage(named: "kimi:default") != nil)
        // The dead account is flagged for re-auth; the healthy one is not.
        #expect(shared.profileNeedsAuth(named: "codex:default") == true)
        #expect(shared.profileNeedsAuth(named: "kimi:default") == false)
    }

    @Test("no clausona and no agents is a complete no-op")
    func noOpWhenNothingInstalled() async {
        let shared = MockSharedFileService()
        let discovery = MockAgentDiscovery()
        let service = makeService(
            shared: shared, discovery: discovery,
            codexAuth: MockCodexAuthService(), codexClient: MockCodexAPIClient(),
            kimiAuth: MockKimiAuthService(), kimiClient: MockKimiAPIClient()
        )
        let updated = await service.syncAllProfiles(force: true)
        #expect(updated == false)
        #expect(shared.updateProfileUsageCallCount == 0)
        #expect(shared.knownProfiles.isEmpty)
    }
}
