import WidgetKit
import Foundation
import os.log

private let logger = Logger(subsystem: "com.cryptoverso.myagentslimit.widget", category: "Provider")

/// Timeline provider shared by every widget kind. The `SelectProfileIntent`
/// configuration decides which account's snapshot is rendered:
/// - "Active account" (default) -> the legacy single-account cache, i.e. the
///   default `Claude Code-credentials` Keychain identity.
/// - a clausona profile name -> that profile's snapshot from `profileUsages`.
struct ProfileProvider: AppIntentTimelineProvider {
    typealias Entry = UsageEntry
    typealias Intent = SelectProfileIntent

    private let sharedFile = SharedFileService()

    func placeholder(in context: Context) -> UsageEntry {
        .placeholder
    }

    func snapshot(for configuration: SelectProfileIntent, in context: Context) async -> UsageEntry {
        if context.isPreview {
            return .placeholder
        }
        return fetchEntry(for: configuration)
    }

    func timeline(for configuration: SelectProfileIntent, in context: Context) async -> Timeline<UsageEntry> {
        let entry = fetchEntry(for: configuration)
        // Re-request timeline after 3 minutes so the "Upd. X ago" label and
        // countdowns stay fresh between app-driven reloads (the app also
        // force-reloads all widget timelines on every successful sync).
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 3, to: Date()) ?? Date()
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }

    private func fetchEntry(for configuration: SelectProfileIntent) -> UsageEntry {
        sharedFile.invalidateCache()
        // The views read theme + pacing schedule via WidgetTheme's own shared
        // instance; invalidate it too so workweek / theme changes propagate.
        WidgetTheme.invalidate()

        // Stored as a plain String (see SelectProfileIntent). New configs
        // store the picker label ("Claude - a@b.c", "Kimi"); older configs
        // stored the bare storage key ("Principal"). Both resolve here; any
        // value that matches neither - nil, the localized "Active account"
        // option, a renamed/removed account - follows the active account,
        // which is also the single-account (no clausona) behaviour.
        let raw = configuration.profileName
        let metas = sharedFile.knownProfiles
        let profileName = raw.flatMap { stored in
            metas.first(where: { $0.name == stored || $0.pickerLabel == stored })?.name
        }

        logger.info("fetchEntry: raw=\(raw ?? "nil", privacy: .public), resolved=\(profileName ?? "active", privacy: .public), known=\(metas.map(\.name), privacy: .public), isConfigured=\(self.sharedFile.isConfigured)")

        if let profileName {
            return profileEntry(named: profileName)
        }
        return activeAccountEntry()
    }

    /// Legacy single-account path: whatever the main app synced for the
    /// default Keychain identity.
    private func activeAccountEntry() -> UsageEntry {
        guard sharedFile.isConfigured else {
            logger.error("Widget: not configured")
            return .unconfigured
        }

        if let cached = sharedFile.cachedUsage {
            let lastSync = sharedFile.lastSyncDate
            let meta = accountMeta(forProfileNamed: nil)
            return UsageEntry(
                date: Date(),
                usage: cached.usage,
                isStale: isStale(lastSync),
                lastSync: lastSync,
                lastWeekDailyTotals: sharedFile.lastWeekDailyTotals,
                provider: meta?.provider,
                accountLabel: accountLabel(for: meta),
                tokenStats: tokenStats(for: meta)
            )
        }

        return UsageEntry(date: Date(), usage: nil, error: String(localized: "error.nodata"))
    }

    /// Multi-account path: snapshot synced for a specific clausona profile.
    private func profileEntry(named name: String) -> UsageEntry {
        guard let cached = sharedFile.profileUsage(named: name) else {
            logger.error("Widget: no snapshot for profile '\(name, privacy: .public)' yet")
            return UsageEntry(
                date: Date(),
                usage: nil,
                error: String(format: String(localized: "widget.profile.nodata"), name),
                profileName: name
            )
        }

        let lastSync = sharedFile.profileSyncDate(named: name)
        let meta = accountMeta(forProfileNamed: name)
        return UsageEntry(
            date: Date(),
            usage: cached.usage,
            isStale: isStale(lastSync),
            lastSync: lastSync,
            lastWeekDailyTotals: nil,
            profileName: name,
            provider: meta?.provider,
            accountLabel: accountLabel(for: meta),
            tokenStats: tokenStats(for: meta)
        )
    }

    /// Today's local token totals for the account, when the main app already
    /// aggregated them from the CLI session logs.
    private func tokenStats(for meta: SharedProfileMeta?) -> AccountTokenStats? {
        guard let meta else { return nil }
        return sharedFile.profileTokenStats(named: meta.name)
    }

    /// Resolves the badge text for an entry in the `{Provider} - {account}`
    /// format (e.g. `Kimi - user@gmail.com`), matching the dashboard account
    /// switcher. For the "Active account" sentinel (`name == nil`) this
    /// resolves to the primary profile so a default widget still shows which
    /// account it tracks - nil (no badge) only when no multi-account setup
    /// exists, matching single-account behaviour.
    private func accountMeta(forProfileNamed name: String?) -> SharedProfileMeta? {
        let profiles = sharedFile.knownProfiles
        if let name {
            return profiles.first(where: { $0.name == name })
        }
        return profiles.first(where: \.isPrimary)
    }

    private func accountLabel(for meta: SharedProfileMeta?) -> String? {
        meta?.pickerLabel
    }

    private func isStale(_ lastSync: Date?) -> Bool {
        guard let lastSync else { return true }
        return Date().timeIntervalSince(lastSync) > 900 // 15min - only stale if truly old
    }
}
