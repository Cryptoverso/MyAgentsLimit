import Foundation

final class SharedFileService: SharedFileServiceProtocol, @unchecked Sendable {
    private static let directoryName = "com.myagentslimit.shared"
    private static let fileName = "shared.json"

    private var realHomeDirectory: String {
        guard let pw = getpwuid(getuid()) else { return NSHomeDirectory() }
        return String(cString: pw.pointee.pw_dir)
    }

    /// Root directory for shared data. Uses the home-relative
    /// `~/Library/Application Support/com.myagentslimit.shared/` path:
    /// the main app is desandboxed and writes freely; the sandboxed widget
    /// reads it via the `temporary-exception.files.home-relative-path.read-only`
    /// entitlement. Both processes agree on the path without an App Group
    /// (which would require provisioning profiles).
    private var rootDirectoryURL: URL {
        URL(fileURLWithPath: realHomeDirectory)
            .appendingPathComponent("Library/Application Support")
            .appendingPathComponent(Self.directoryName)
    }

    private var sharedFileURL: URL {
        rootDirectoryURL.appendingPathComponent(Self.fileName)
    }

    // MARK: - SharedData

    private struct SharedData: Codable {
        var cachedUsage: CachedUsage?
        var lastSyncDate: Date?
        var theme: ThemeColors?
        var thresholds: UsageThresholds?
        var smartColorEnabled: Bool?
        /// Persisted as the raw rawValue (e.g. "balanced") so older widget
        /// builds that don't know about the profile field still decode the
        /// rest of the JSON cleanly. Decoded back through the enum's
        /// `init?(rawValue:)` so an unknown future value falls back to nil
        /// (and the getter returns `.default`).
        var smartColorProfile: String?
        /// Last 7 days of token totals (oldest first, today last). Powers the
        /// History Sparkline widget without forcing the widget process to
        /// re-parse JSONL files. Updated by MonitoringInsightsStore once a
        /// day after its 7d bucketing computes.
        var lastWeekDailyTotals: [Int]?
        /// Date the lastWeekDailyTotals were last refreshed. Lets the widget
        /// degrade gracefully if data is older than 36h (label "stale").
        var lastWeekTotalsRefreshedAt: Date?
        /// Workweek pacing: whether the feature is on. Optional so older widget
        /// builds decode the rest of the JSON cleanly (getter falls back).
        var pacingWorkweekEnabled: Bool?
        /// Active weekday numbers (Gregorian 1=Sun ... 7=Sat) when workweek
        /// pacing is on. nil -> Mon-Fri default in the getter.
        var pacingActiveDays: [Int]?
        /// Active-hours narrowing within the active days (optional, backward
        /// compatible). nil -> full days.
        var pacingHoursEnabled: Bool?
        var pacingStartHour: Int?
        var pacingEndHour: Int?
        /// Per-clausona-profile usage snapshots, keyed by profile name.
        /// Written by ProfileUsageSyncService in the main app; read by the
        /// widget when a desktop widget is configured for a specific account.
        var profileUsages: [String: CachedUsage]?
        /// Last successful sync date per profile name.
        var profileSyncDates: [String: Date]?
        /// Profiles discovered in the clausona registry, persisted so the
        /// sandboxed widget can populate its account picker without reading
        /// `~/.clausona` itself. Empty/nil when clausona is not installed.
        var knownProfiles: [SharedProfileMeta]?
        /// Today's local token totals per account (model + input/output),
        /// aggregated by TokenStatsService from each CLI's session logs.
        /// Keyed like profileUsages (clausona name / `codex:default` / ...).
        var profileTokenStats: [String: AccountTokenStats]?
        /// Per-account "session expired / sign in again" flags, written by
        /// ProfileUsageSyncService when an account's credentials stop working
        /// (dead OAuth grant, expired/missing token). Drives the auth banner
        /// per account instead of the old global errorState, which leaked
        /// the PRIMARY account's auth problems onto healthy accounts.
        var profileNeedsAuth: [String: Bool]?
    }

    /// In-memory cache - avoids redundant disk reads within the same process.
    /// Each process (app, widget) has its own SharedFileService instance, so no cross-process staleness.
    private var cachedData: SharedData?

    private func load() -> SharedData {
        if let cached = cachedData { return cached }

        var result = SharedData()
        let coordinator = NSFileCoordinator()
        var error: NSError?
        coordinator.coordinate(readingItemAt: sharedFileURL, options: [], error: &error) { url in
            guard let data = try? Data(contentsOf: url) else { return }
            if let decoded = try? JSONDecoder().decode(SharedData.self, from: data) {
                result = decoded
            }
        }
        cachedData = result
        return result
    }

    /// Reads the latest on-disk state, bypassing the in-memory cache. The app
    /// holds one `SharedFileService` per store (UsageStore / SettingsStore /
    /// ThemeStore), each with its own `cachedData`. A read-modify-write off a
    /// stale per-instance cache silently reverts fields another instance just
    /// wrote (e.g. a usage refresh clobbering the pacing schedule the settings
    /// store saved). Update paths read fresh so writes MERGE instead of clobber.
    private func loadFresh() -> SharedData {
        cachedData = nil
        return load()
    }

    private func save(_ shared: SharedData) {
        let dir = sharedFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let coordinator = NSFileCoordinator()
        var error: NSError?
        coordinator.coordinate(writingItemAt: sharedFileURL, options: .forReplacing, error: &error) { url in
            try? JSONEncoder().encode(shared).write(to: url, options: .atomic)
        }
        cachedData = shared
    }

    // MARK: - SharedFileServiceProtocol

    var fileURL: URL { sharedFileURL }

    func invalidateCache() {
        cachedData = nil
    }

    var isConfigured: Bool { cachedUsage != nil }

    var cachedUsage: CachedUsage? {
        load().cachedUsage
    }

    var lastSyncDate: Date? {
        load().lastSyncDate
    }

    var theme: ThemeColors {
        load().theme ?? .default
    }

    var thresholds: UsageThresholds {
        load().thresholds ?? .default
    }

    var smartColorEnabled: Bool {
        load().smartColorEnabled ?? true
    }

    var smartColorProfile: SmartColorProfile {
        guard let raw = load().smartColorProfile,
              let profile = SmartColorProfile(rawValue: raw) else {
            return .default
        }
        return profile
    }

    func updateAfterSync(usage: CachedUsage, syncDate: Date) {
        var data = loadFresh()
        data.cachedUsage = usage
        data.lastSyncDate = syncDate
        save(data)
    }

    func updateTheme(_ theme: ThemeColors, thresholds: UsageThresholds) {
        var data = loadFresh()
        data.theme = theme
        data.thresholds = thresholds
        save(data)
    }

    func updateSmartColorEnabled(_ enabled: Bool) {
        var data = loadFresh()
        data.smartColorEnabled = enabled
        save(data)
    }

    func updateSmartColorProfile(_ profile: SmartColorProfile) {
        var data = loadFresh()
        data.smartColorProfile = profile.rawValue
        save(data)
    }

    /// Workweek pacing schedule. The widget reads this so it computes pacing
    /// identically to the app. Falls back to Mon-Fri days / disabled when absent.
    var pacingSchedule: PacingSchedule {
        let data = load()
        return PacingSchedule(
            enabled: data.pacingWorkweekEnabled ?? PacingSchedule.default.enabled,
            activeDays: data.pacingActiveDays.map(Set.init) ?? PacingSchedule.workweek,
            hoursEnabled: data.pacingHoursEnabled ?? PacingSchedule.default.hoursEnabled,
            startHour: data.pacingStartHour ?? PacingSchedule.defaultStartHour,
            endHour: data.pacingEndHour ?? PacingSchedule.defaultEndHour
        )
    }

    func updatePacingSchedule(_ schedule: PacingSchedule) {
        var data = loadFresh()
        data.pacingWorkweekEnabled = schedule.enabled
        data.pacingActiveDays = Array(schedule.activeDays).sorted()
        data.pacingHoursEnabled = schedule.hoursEnabled
        data.pacingStartHour = schedule.startHour
        data.pacingEndHour = schedule.endHour
        save(data)
    }

    // MARK: - Multi-profile (clausona)

    /// Usage snapshot for a specific clausona profile, if synced already.
    func profileUsage(named name: String) -> CachedUsage? {
        load().profileUsages?[name]
    }

    /// Last successful sync date for a specific clausona profile.
    func profileSyncDate(named name: String) -> Date? {
        load().profileSyncDates?[name]
    }

    /// Profiles the main app discovered in the clausona registry.
    var knownProfiles: [SharedProfileMeta] {
        load().knownProfiles ?? []
    }

    func updateProfileUsage(profileName: String, usage: CachedUsage, syncDate: Date) {
        var data = loadFresh()
        var usages = data.profileUsages ?? [:]
        usages[profileName] = usage
        data.profileUsages = usages
        var dates = data.profileSyncDates ?? [:]
        dates[profileName] = syncDate
        data.profileSyncDates = dates
        save(data)
    }

    /// Replaces the known-profile list and drops cached usage of profiles that
    /// no longer exist in the registry (renamed/removed in clausona).
    func updateKnownProfiles(_ profiles: [SharedProfileMeta]) {
        var data = loadFresh()
        data.knownProfiles = profiles
        let valid = Set(profiles.map(\.name))
        data.profileUsages = data.profileUsages?.filter { valid.contains($0.key) }
        data.profileSyncDates = data.profileSyncDates?.filter { valid.contains($0.key) }
        data.profileTokenStats = data.profileTokenStats?.filter { valid.contains($0.key) }
        data.profileNeedsAuth = data.profileNeedsAuth?.filter { valid.contains($0.key) }
        save(data)
    }

    /// Today's token stats for a specific account, if collected already.
    /// Returns nil for stats from a previous day so the widget never shows
    /// stale totals.
    func profileTokenStats(named name: String) -> AccountTokenStats? {
        guard let stats = load().profileTokenStats?[name], stats.isFromToday else { return nil }
        return stats
    }

    func updateProfileTokenStats(profileName: String, stats: AccountTokenStats) {
        var data = loadFresh()
        var all = data.profileTokenStats ?? [:]
        all[profileName] = stats
        data.profileTokenStats = all
        save(data)
    }

    /// True when the account's session is dead and it needs a fresh sign-in.
    func profileNeedsAuth(named name: String) -> Bool {
        load().profileNeedsAuth?[name] ?? false
    }

    func updateProfileNeedsAuth(profileName: String, needsAuth: Bool) {
        var data = loadFresh()
        var all = data.profileNeedsAuth ?? [:]
        all[profileName] = needsAuth ? true : nil
        data.profileNeedsAuth = all
        save(data)
    }

    /// Last 7 daily token totals (oldest first). nil until first MonitoringInsightsStore refresh.
    var lastWeekDailyTotals: [Int]? {
        load().lastWeekDailyTotals
    }

    var lastWeekTotalsRefreshedAt: Date? {
        load().lastWeekTotalsRefreshedAt
    }

    func updateLastWeekDailyTotals(_ totals: [Int], refreshedAt: Date = Date()) {
        var data = loadFresh()
        data.lastWeekDailyTotals = totals
        data.lastWeekTotalsRefreshedAt = refreshedAt
        save(data)
    }

    func clear() {
        let empty = SharedData()
        save(empty)
    }
}
