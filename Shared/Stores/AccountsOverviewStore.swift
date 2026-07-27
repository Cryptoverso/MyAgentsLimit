import Foundation
import Combine

/// One account row in the sidebar / Overview screen: the profile metadata
/// plus its cached usage snapshot and last sync date, read from the shared
/// JSON (written by ProfileUsageSyncService).
struct AccountOverviewRow: Identifiable {
    let meta: SharedProfileMeta
    let usage: UsageResponse?
    let lastSync: Date?
    /// True when this account's session is dead and it needs a fresh
    /// sign-in (dead OAuth grant / expired or missing token), as flagged by
    /// ProfileUsageSyncService. Drives the per-account auth banner.
    let needsAuth: Bool

    var id: String { meta.name }

    init(meta: SharedProfileMeta, usage: UsageResponse?, lastSync: Date?, needsAuth: Bool = false) {
        self.meta = meta
        self.usage = usage
        self.lastSync = lastSync
        self.needsAuth = needsAuth
    }

    /// Session (5h) utilization, when the account has that window.
    var sessionPct: Double? { usage?.fiveHour?.utilization }
    /// Weekly utilization, when the account has that window.
    var weeklyPct: Double? { usage?.sevenDay?.utilization }

    /// Coarse health used for the sidebar dot and the Overview status label:
    /// driven by the worst of session/weekly. Thresholds: <50 healthy,
    /// 50-85 attention, >85 critical; no data at all -> unknown (grey).
    /// A dead session overrides everything: the account needs re-auth.
    var health: AccountHealth {
        if needsAuth { return .critical }
        let worst = max(sessionPct ?? 0, weeklyPct ?? 0)
        guard sessionPct != nil || weeklyPct != nil else { return .unknown }
        if worst > 85 { return .critical }
        if worst >= 50 { return .attention }
        return .healthy
    }
}

enum AccountHealth: Equatable {
    case healthy, attention, critical, unknown
}

/// Feeds the sidebar account list and the Overview screen with one row per
/// known account. Pure cache reads - usage snapshots are written by
/// ProfileUsageSyncService, so reloads are cheap and never hit the network.
@MainActor
final class AccountsOverviewStore: ObservableObject {
    @Published private(set) var rows: [AccountOverviewRow] = []

    private let sharedFile: SharedFileServiceProtocol

    init(sharedFile: SharedFileServiceProtocol = SharedFileService()) {
        self.sharedFile = sharedFile
    }

    /// Re-reads the shared JSON (bypassing the in-memory cache) and rebuilds
    /// the row list. Call on appear and whenever a sync completes.
    func reload() {
        sharedFile.invalidateCache()
        rows = sharedFile.knownProfiles.map { meta in
            AccountOverviewRow(
                meta: meta,
                usage: sharedFile.profileUsage(named: meta.name)?.usage,
                lastSync: sharedFile.profileSyncDate(named: meta.name),
                needsAuth: sharedFile.profileNeedsAuth(named: meta.name)
            )
        }
    }

    /// Rows grouped by provider, in the fixed sidebar order
    /// (Claude / OpenAI / Moonshot), for section rendering.
    var groupedRows: [(provider: AgentProvider, rows: [AccountOverviewRow])] {
        AgentProvider.allCases.map { provider in
            (provider, rows.filter { $0.meta.agentProvider == provider })
        }
    }

    func row(for accountName: String) -> AccountOverviewRow? {
        rows.first { $0.meta.name == accountName }
    }
}
