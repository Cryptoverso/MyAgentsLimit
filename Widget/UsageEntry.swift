import WidgetKit
import Foundation

struct UsageEntry: TimelineEntry {
    let date: Date
    let usage: UsageResponse?
    let error: String?
    let isStale: Bool
    let lastSync: Date?
    /// 7 daily token totals (oldest first). Only populated for the
    /// History Sparkline widget. Refreshed by the main app once a day.
    let lastWeekDailyTotals: [Int]?
    /// clausona profile or namespaced agent account id (`codex:default`,
    /// `kimi:default`) this entry belongs to. nil = the active/default
    /// account (single-account behaviour).
    let profileName: String?
    /// Raw `AgentProvider` value for the account this entry tracks. nil =
    /// Claude (the original single-provider behaviour).
    let provider: String?
    /// Display label for the badge: the account e-mail when known, else the
    /// profile name / provider display name. nil when no multi-account setup
    /// exists, so widgets render exactly like the original with no badge.
    let accountLabel: String?
    /// Today's local token totals (model + input/output) for the tracked
    /// account, aggregated by the main app from the CLI session logs.
    let tokenStats: AccountTokenStats?

    /// Provider of the tracked account, defaulting to Claude for entries
    /// written before multi-agent support.
    var agentProvider: AgentProvider {
        provider.flatMap(AgentProvider.init(rawValue:)) ?? .claude
    }

    init(
        date: Date,
        usage: UsageResponse?,
        error: String? = nil,
        isStale: Bool = false,
        lastSync: Date? = nil,
        lastWeekDailyTotals: [Int]? = nil,
        profileName: String? = nil,
        provider: String? = nil,
        accountLabel: String? = nil,
        tokenStats: AccountTokenStats? = nil
    ) {
        self.date = date
        self.usage = usage
        self.error = error
        self.isStale = isStale
        self.lastSync = lastSync
        self.lastWeekDailyTotals = lastWeekDailyTotals
        self.profileName = profileName
        self.provider = provider
        self.accountLabel = accountLabel
        self.tokenStats = tokenStats
    }

    private static let iso8601Formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func iso8601String(from date: Date) -> String {
        iso8601Formatter.string(from: date)
    }

    static var placeholder: UsageEntry {
        UsageEntry(
            date: Date(),
            usage: UsageResponse(
                fiveHour: UsageBucket(utilization: 35, resetsAt: iso8601String(from: Date().addingTimeInterval(3600))),
                sevenDay: UsageBucket(utilization: 52, resetsAt: iso8601String(from: Date().addingTimeInterval(86400 * 3))),
                sevenDaySonnet: UsageBucket(utilization: 12, resetsAt: iso8601String(from: Date().addingTimeInterval(86400 * 3)))
            ),
            lastWeekDailyTotals: [120_000, 180_000, 95_000, 240_000, 310_000, 150_000, 220_000]
        )
    }

    static var unconfigured: UsageEntry {
        UsageEntry(date: Date(), usage: nil, error: String(localized: "error.notoken"))
    }
}
