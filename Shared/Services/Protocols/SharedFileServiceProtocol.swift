import Foundation

protocol SharedFileServiceProtocol: Sendable {
    var fileURL: URL { get }
    var isConfigured: Bool { get }
    var cachedUsage: CachedUsage? { get }
    var lastSyncDate: Date? { get }
    var theme: ThemeColors { get }
    var thresholds: UsageThresholds { get }
    var smartColorEnabled: Bool { get }
    var smartColorProfile: SmartColorProfile { get }
    var pacingSchedule: PacingSchedule { get }
    var lastWeekDailyTotals: [Int]? { get }
    var lastWeekTotalsRefreshedAt: Date? { get }
    var knownProfiles: [SharedProfileMeta] { get }

    func profileUsage(named name: String) -> CachedUsage?
    func profileSyncDate(named name: String) -> Date?
    func profileTokenStats(named name: String) -> AccountTokenStats?
    func profileNeedsAuth(named name: String) -> Bool
    func updateProfileUsage(profileName: String, usage: CachedUsage, syncDate: Date)
    func updateProfileTokenStats(profileName: String, stats: AccountTokenStats)
    func updateProfileNeedsAuth(profileName: String, needsAuth: Bool)
    func updateKnownProfiles(_ profiles: [SharedProfileMeta])

    func invalidateCache()
    func updateAfterSync(usage: CachedUsage, syncDate: Date)
    func updateTheme(_ theme: ThemeColors, thresholds: UsageThresholds)
    func updateSmartColorEnabled(_ enabled: Bool)
    func updateSmartColorProfile(_ profile: SmartColorProfile)
    func updatePacingSchedule(_ schedule: PacingSchedule)
    func updateLastWeekDailyTotals(_ totals: [Int], refreshedAt: Date)
    func clear()
}
