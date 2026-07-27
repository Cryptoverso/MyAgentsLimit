import Foundation
import os.log

private let logger = Logger(subsystem: "com.cryptoverso.myagentslimit", category: "ProfileUsageSync")

/// Keeps a usage snapshot per monitored account in the shared JSON so each
/// desktop widget can be pinned to a different account.
///
/// Two account families feed the same `profileUsages` map:
/// - Claude: every profile found in `~/.clausona/profiles.json` (bare profile
///   name as key, unchanged since the clausona-only days).
/// - Codex / Kimi: auto-discovered CLI accounts (`AgentDiscoveryService`),
///   keyed by namespaced ids (`codex:default`, `kimi:default`).
///
/// Runs alongside the main single-account flow: the menu bar app keeps showing
/// the default account (primary `Claude Code-credentials` item), while this
/// actor fans out to every other account. When clausona is absent and no other
/// agent CLI is installed this is a no-op and the app behaves exactly like
/// the single-account original.
///
/// Cache-first by design: every screen (dashboard, popover, widgets) only
/// ever reads the snapshot this actor writes to the shared file - nothing
/// re-fetches on account switch. Fetches happen only on the configured tick
/// (`setSyncInterval`, mirrored from Settings > Refresh interval) or a forced
/// manual refresh.
///
/// Token resolution per Claude profile is intentionally narrower than
/// TokenProvider: only the profile's own Keychain item and its
/// `<configDir>/.credentials.json` are consulted. The Claude Desktop
/// `config.json` fallback is excluded - it belongs to whatever account Claude
/// Desktop is signed into and would leak the wrong account's usage into a
/// profile slot. Codex/Kimi tokens come from their own auth services, which
/// refresh expired OAuth tokens and persist the rotation.
actor ProfileUsageSyncService: ProfileUsageSyncServiceProtocol {
    private let registryReader: ClausonaRegistryReaderProtocol
    private let apiClient: APIClientProtocol
    private let sharedFileService: SharedFileServiceProtocol
    private let agentDiscovery: AgentDiscoveryServiceProtocol
    private let codexAuth: CodexAuthServiceProtocol
    private let codexClient: CodexAPIClientProtocol
    private let kimiAuth: KimiAuthServiceProtocol
    private let kimiClient: KimiAPIClientProtocol
    private let tokenStats: TokenStatsServiceProtocol

    /// Per-profile in-memory credential cache - avoids a Keychain shell-out on
    /// every tick. Invalidated per profile on 401/403.
    private var credentialCache: [String: ClaudeCredentials] = [:]
    private var lastSync: Date?
    private var isSyncing = false
    private var minSyncInterval: TimeInterval
    /// Per-profile 429 backoff (secondary profiles only - see `sync(profile:)`).
    /// Without this, a rate-limited secondary account would get re-fetched
    /// every sync cycle just like the primary bug this file used to have.
    private var nextAllowedRetry: [String: Date] = [:]
    private var consecutiveRateLimits: [String: Int] = [:]

    private var proxyConfig: ProxyConfig?

    init(
        registryReader: ClausonaRegistryReaderProtocol = ClausonaRegistryReader(),
        apiClient: APIClientProtocol = APIClient(),
        sharedFileService: SharedFileServiceProtocol = SharedFileService(),
        agentDiscovery: AgentDiscoveryServiceProtocol = AgentDiscoveryService(),
        codexAuth: CodexAuthServiceProtocol = CodexAuthService(),
        codexClient: CodexAPIClientProtocol = CodexAPIClient(),
        kimiAuth: KimiAuthServiceProtocol = KimiAuthService(),
        kimiClient: KimiAPIClientProtocol = KimiAPIClient(),
        tokenStats: TokenStatsServiceProtocol = TokenStatsService(),
        minSyncInterval: TimeInterval = 300
    ) {
        self.registryReader = registryReader
        self.apiClient = apiClient
        self.sharedFileService = sharedFileService
        self.agentDiscovery = agentDiscovery
        self.codexAuth = codexAuth
        self.codexClient = codexClient
        self.kimiAuth = kimiAuth
        self.kimiClient = kimiClient
        self.tokenStats = tokenStats
        self.minSyncInterval = minSyncInterval
    }

    func setProxyConfig(_ config: ProxyConfig?) {
        proxyConfig = config
    }

    func setSyncInterval(_ interval: TimeInterval) {
        minSyncInterval = interval
    }

    @discardableResult
    func syncAllProfiles(force: Bool = false) async -> Bool {
        guard !isSyncing else { return false }
        if !force, let last = lastSync, Date().timeIntervalSince(last) < minSyncInterval {
            return false
        }
        isSyncing = true
        defer { isSyncing = false }

        let profiles = registryReader.readProfiles()
        let agentAccounts = agentDiscovery.discoverAccounts()
        sharedFileService.updateKnownProfiles(
            profiles.map { SharedProfileMeta(name: $0.name, email: $0.email, isPrimary: $0.isPrimary) }
                + agentAccounts.map(\.meta)
        )
        guard !profiles.isEmpty || !agentAccounts.isEmpty else { return false }

        lastSync = Date()
        var updatedAny = false
        for profile in profiles {
            if await sync(profile: profile, force: force) { updatedAny = true }
        }
        for account in agentAccounts {
            if await syncAgent(account, force: force) { updatedAny = true }
        }
        syncTokenStats(profiles: profiles, agentAccounts: agentAccounts)
        return updatedAny
    }

    // MARK: - Local token stats (today)

    /// Aggregates today's token totals from each CLI's local session logs and
    /// stores them next to the usage snapshots. Pure file I/O - independent of
    /// API health, so it runs even when an account's fetch failed. Covers the
    /// primary Claude profile too (its usage fetch is owned by the main flow,
    /// but log scanning is free of rate limits).
    private func syncTokenStats(profiles: [ClausonaProfile], agentAccounts: [MonitoredAccount]) {
        for profile in profiles {
            if let stats = tokenStats.claudeStats(configDir: profile.configDir) {
                sharedFileService.updateProfileTokenStats(profileName: profile.name, stats: stats)
            }
        }
        for account in agentAccounts {
            let stats: AccountTokenStats?
            switch account.provider {
            case .codex: stats = tokenStats.codexStats()
            case .kimi: stats = tokenStats.kimiStats()
            case .claude: continue
            }
            if let stats {
                sharedFileService.updateProfileTokenStats(profileName: account.id, stats: stats)
            }
        }
    }

    // MARK: - Per-agent sync (Codex / Kimi)

    /// Syncs one auto-discovered agent account. Mirrors the secondary-profile
    /// rules: per-account 401/429 backoff (the shared `nextAllowedRetry` /
    /// `consecutiveRateLimits` maps keyed by account id), dead-session skips
    /// without hammering the API, and tolerant error handling - one broken
    /// agent must never block the others.
    private func syncAgent(_ account: MonitoredAccount, force: Bool) async -> Bool {
        if !force, let retryAfter = nextAllowedRetry[account.id], Date() < retryAfter {
            return false
        }

        do {
            let usage: UsageResponse
            switch account.provider {
            case .codex:
                let tokens = try await codexAuth.validTokens()
                usage = try await codexClient.fetchUsage(accessToken: tokens.accessToken, accountID: tokens.accountID, proxyConfig: proxyConfig)
            case .kimi:
                let token = try await kimiAuth.validAccessToken()
                usage = try await kimiClient.fetchUsage(accessToken: token, proxyConfig: proxyConfig)
                // Kimi has no e-mail anywhere; keep the membership tier as
                // the account descriptor for pickers/badges.
                KimiAccountLabel.store(membershipLevel: kimiClient.lastMembershipLevel)
            case .claude:
                // Claude accounts flow through the clausona path above.
                return false
            }

            let now = Date()
            sharedFileService.updateProfileUsage(
                profileName: account.id,
                usage: CachedUsage(usage: usage, fetchDate: now),
                syncDate: now
            )
            sharedFileService.updateProfileNeedsAuth(profileName: account.id, needsAuth: false)
            nextAllowedRetry[account.id] = nil
            consecutiveRateLimits[account.id] = nil
            return true
        } catch let error as AgentAuthError {
            // Dead session (refresh grant rejected): flag the account as
            // needing a fresh sign-in (the detail screen shows its auth
            // banner from this) and skip quietly until the user signs in
            // again in the CLI - retrying every tick would just spam the
            // auth endpoint (same rule as idle clausona profiles).
            if error == .sessionExpired {
                sharedFileService.updateProfileNeedsAuth(profileName: account.id, needsAuth: true)
                logger.info("Agent '\(account.id, privacy: .public)': session expired, skipping (sign in again in the CLI)")
            } else {
                logger.error("Agent '\(account.id, privacy: .public)' auth failed: \(error.localizedDescription, privacy: .public)")
            }
            return false
        } catch let error as APIError {
            switch error {
            case .tokenExpired:
                // The auth service minted a token the API still rejected:
                // back off instead of refreshing every tick.
                let result = RateLimitBackoff.nextRetryDate(
                    consecutiveRateLimits: consecutiveRateLimits[account.id] ?? 0,
                    serverRetryAfter: nil
                )
                consecutiveRateLimits[account.id] = result.consecutiveRateLimits
                nextAllowedRetry[account.id] = result.date
            case .rateLimited(let retryAfter, _, _):
                let result = RateLimitBackoff.nextRetryDate(
                    consecutiveRateLimits: consecutiveRateLimits[account.id] ?? 0,
                    serverRetryAfter: retryAfter
                )
                consecutiveRateLimits[account.id] = result.consecutiveRateLimits
                nextAllowedRetry[account.id] = result.date
            default:
                break
            }
            logger.error("Agent '\(account.id, privacy: .public)' sync failed: \(String(describing: error), privacy: .public)")
            return false
        } catch {
            logger.error("Agent '\(account.id, privacy: .public)' sync failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: - Per-profile sync

    private func sync(profile: ClausonaProfile, force: Bool) async -> Bool {
        // The primary profile shares the exact same Keychain token and
        // rate-limit budget as the main UsageStore flow, which already owns
        // fetch + backoff for it (RateLimitBackoff, up to a 6h exponential
        // ladder on 429). Fetching it AGAIN here would silently double the
        // request rate against that token - defeating the backoff and
        // triggering 429s faster. Only ever mirror whatever the main flow
        // already has; never fetch it independently.
        if profile.isPrimary {
            guard let cached = sharedFileService.cachedUsage else { return false }
            let syncDate = sharedFileService.lastSyncDate ?? cached.fetchDate
            guard sharedFileService.profileSyncDate(named: profile.name) != syncDate else { return false }
            sharedFileService.updateProfileUsage(profileName: profile.name, usage: cached, syncDate: syncDate)
            return true
        }

        if !force, let retryAfter = nextAllowedRetry[profile.name], Date() < retryAfter {
            return false
        }

        guard let credentials = resolveCredentials(for: profile, forceReread: force) else {
            logger.info("Profile '\(profile.name, privacy: .public)': no token source (run `clausona login \(profile.name, privacy: .public)`?)")
            sharedFileService.updateProfileNeedsAuth(profileName: profile.name, needsAuth: true)
            return false
        }

        // A secondary profile's access token is only refreshed while Claude
        // Code runs under that profile, so an idle profile carries an expired
        // token for as long as it stays idle. Requesting with it is a
        // guaranteed 401, and repeating that every tick is what drove the
        // account into a 429 lockout. Skip the request and wait for the
        // credential file/Keychain item to change on disk.
        if credentials.isExpired() {
            credentialCache[profile.name] = nil
            logger.info("Profile '\(profile.name, privacy: .public)': token expired, skipping fetch (run `clausona login \(profile.name, privacy: .public)` or use the profile once to refresh it)")
            sharedFileService.updateProfileNeedsAuth(profileName: profile.name, needsAuth: true)
            return false
        }

        do {
            let ok = try await fetchAndStore(profile: profile, token: credentials.accessToken)
            if ok {
                sharedFileService.updateProfileNeedsAuth(profileName: profile.name, needsAuth: false)
            }
            nextAllowedRetry[profile.name] = nil
            consecutiveRateLimits[profile.name] = nil
            return ok
        } catch let error as APIError {
            switch error {
            case .tokenExpired:
                // Rejected despite a payload that looked live: either the
                // token rotated (re-read may pick up the new one) or the
                // server disagrees with the local expiry. Retry once with a
                // fresh read, then back off - an unauthenticated profile
                // retried every tick is exactly what triggers a 429 lockout.
                credentialCache[profile.name] = nil
                if let fresh = resolveCredentials(for: profile, forceReread: true),
                   fresh.accessToken != credentials.accessToken,
                   !fresh.isExpired(),
                   let ok = try? await fetchAndStore(profile: profile, token: fresh.accessToken) {
                    nextAllowedRetry[profile.name] = nil
                    consecutiveRateLimits[profile.name] = nil
                    if ok {
                        sharedFileService.updateProfileNeedsAuth(profileName: profile.name, needsAuth: false)
                    }
                    return ok
                }
                sharedFileService.updateProfileNeedsAuth(profileName: profile.name, needsAuth: true)
                let result = RateLimitBackoff.nextRetryDate(
                    consecutiveRateLimits: consecutiveRateLimits[profile.name] ?? 0,
                    serverRetryAfter: nil
                )
                consecutiveRateLimits[profile.name] = result.consecutiveRateLimits
                nextAllowedRetry[profile.name] = result.date
            case .rateLimited(let retryAfter, _, _):
                let result = RateLimitBackoff.nextRetryDate(
                    consecutiveRateLimits: consecutiveRateLimits[profile.name] ?? 0,
                    serverRetryAfter: retryAfter
                )
                consecutiveRateLimits[profile.name] = result.consecutiveRateLimits
                nextAllowedRetry[profile.name] = result.date
            default:
                break
            }
            logger.error("Profile '\(profile.name, privacy: .public)' sync failed: \(String(describing: error), privacy: .public)")
            return false
        } catch {
            logger.error("Profile '\(profile.name, privacy: .public)' sync failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func fetchAndStore(profile: ClausonaProfile, token: String) async throws -> Bool {
        let usage = try await apiClient.fetchUsage(token: token, proxyConfig: proxyConfig)
        let now = Date()
        sharedFileService.updateProfileUsage(
            profileName: profile.name,
            usage: CachedUsage(usage: usage, fetchDate: now),
            syncDate: now
        )
        return true
    }

    /// Reads the profile's credentials, preferring the in-memory cache.
    /// A cached-but-expired entry is always re-read: the whole point of the
    /// cache is to skip Keychain shell-outs on the happy path, not to pin a
    /// dead token in memory once Claude Code has refreshed it on disk.
    private func resolveCredentials(for profile: ClausonaProfile, forceReread: Bool = false) -> ClaudeCredentials? {
        if !forceReread, let cached = credentialCache[profile.name], !cached.isExpired() {
            return cached
        }

        let service = registryReader.keychainService(forConfigDir: profile.configDir)
        if let credentials = SecurityCLIReader(service: service).readCredentials() {
            credentialCache[profile.name] = credentials
            return credentials
        }
        let credentialsPath = profile.configDir + "/.credentials.json"
        if let credentials = CredentialsFileReader(filePath: credentialsPath).readCredentials() {
            credentialCache[profile.name] = credentials
            return credentials
        }
        return nil
    }
}
