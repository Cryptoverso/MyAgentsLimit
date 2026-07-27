import Foundation

final class MockSharedFileService: SharedFileServiceProtocol, @unchecked Sendable {
    var fileURL: URL { URL(fileURLWithPath: "/tmp/mock-shared.json") }

    var _cachedUsage: CachedUsage?
    var _lastSyncDate: Date?
    var _theme: ThemeColors = .default
    var _thresholds: UsageThresholds = .default
    var _smartColorEnabled: Bool = true
    var _smartColorProfile: SmartColorProfile = .default
    var _pacingSchedule: PacingSchedule = .rolling
    var _lastWeekDailyTotals: [Int]?
    var _lastWeekTotalsRefreshedAt: Date?
    var _profileUsages: [String: CachedUsage] = [:]
    var _profileSyncDates: [String: Date] = [:]
    var _knownProfiles: [SharedProfileMeta] = []
    var updateProfileUsageCallCount = 0
    var updateKnownProfilesCallCount = 0
    var updateAfterSyncCallCount = 0
    var updateThemeCallCount = 0
    var updateSmartColorCallCount = 0
    var updateSmartColorProfileCallCount = 0
    var updatePacingScheduleCallCount = 0
    var updateLastWeekDailyTotalsCallCount = 0

    var isConfigured: Bool { _cachedUsage != nil }

    var cachedUsage: CachedUsage? { _cachedUsage }
    var lastSyncDate: Date? { _lastSyncDate }
    var theme: ThemeColors { _theme }
    var thresholds: UsageThresholds { _thresholds }
    var smartColorEnabled: Bool { _smartColorEnabled }
    var smartColorProfile: SmartColorProfile { _smartColorProfile }
    var pacingSchedule: PacingSchedule { _pacingSchedule }
    var lastWeekDailyTotals: [Int]? { _lastWeekDailyTotals }
    var lastWeekTotalsRefreshedAt: Date? { _lastWeekTotalsRefreshedAt }
    var knownProfiles: [SharedProfileMeta] { _knownProfiles }

    func profileUsage(named name: String) -> CachedUsage? { _profileUsages[name] }
    func profileSyncDate(named name: String) -> Date? { _profileSyncDates[name] }

    var _profileTokenStats: [String: AccountTokenStats] = [:]
    var updateProfileTokenStatsCallCount = 0

    func profileTokenStats(named name: String) -> AccountTokenStats? {
        guard let stats = _profileTokenStats[name], stats.isFromToday else { return nil }
        return stats
    }

    func updateProfileTokenStats(profileName: String, stats: AccountTokenStats) {
        updateProfileTokenStatsCallCount += 1
        _profileTokenStats[profileName] = stats
    }

    var _profileNeedsAuth: [String: Bool] = [:]

    func profileNeedsAuth(named name: String) -> Bool { _profileNeedsAuth[name] ?? false }

    func updateProfileNeedsAuth(profileName: String, needsAuth: Bool) {
        _profileNeedsAuth[profileName] = needsAuth ? true : nil
    }

    func updateProfileUsage(profileName: String, usage: CachedUsage, syncDate: Date) {
        updateProfileUsageCallCount += 1
        _profileUsages[profileName] = usage
        _profileSyncDates[profileName] = syncDate
    }

    func updateKnownProfiles(_ profiles: [SharedProfileMeta]) {
        updateKnownProfilesCallCount += 1
        _knownProfiles = profiles
        let valid = Set(profiles.map(\.name))
        _profileUsages = _profileUsages.filter { valid.contains($0.key) }
        _profileSyncDates = _profileSyncDates.filter { valid.contains($0.key) }
        _profileTokenStats = _profileTokenStats.filter { valid.contains($0.key) }
    }

    func updateAfterSync(usage: CachedUsage, syncDate: Date) {
        updateAfterSyncCallCount += 1
        _cachedUsage = usage
        _lastSyncDate = syncDate
    }

    func updateTheme(_ theme: ThemeColors, thresholds: UsageThresholds) {
        updateThemeCallCount += 1
        _theme = theme
        _thresholds = thresholds
    }

    func updateSmartColorEnabled(_ enabled: Bool) {
        updateSmartColorCallCount += 1
        _smartColorEnabled = enabled
    }

    func updateSmartColorProfile(_ profile: SmartColorProfile) {
        updateSmartColorProfileCallCount += 1
        _smartColorProfile = profile
    }

    func updatePacingSchedule(_ schedule: PacingSchedule) {
        updatePacingScheduleCallCount += 1
        _pacingSchedule = schedule
    }

    func updateLastWeekDailyTotals(_ totals: [Int], refreshedAt: Date) {
        updateLastWeekDailyTotalsCallCount += 1
        _lastWeekDailyTotals = totals
        _lastWeekTotalsRefreshedAt = refreshedAt
    }

    func invalidateCache() {}

    func clear() {
        _cachedUsage = nil
        _lastSyncDate = nil
    }
}
