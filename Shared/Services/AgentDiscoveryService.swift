import Foundation

/// Auto-detects the non-Claude agents signed in on this machine.
///
/// Detection is purely file-based (no network): the presence of the CLI's own
/// credential file means the user signed into that agent here. Claude accounts
/// are intentionally excluded — they come from the clausona registry (or the
/// default Keychain identity) through the existing flow.
final class AgentDiscoveryService: AgentDiscoveryServiceProtocol, @unchecked Sendable {
    static let codexAccountID = "codex:default"
    static let kimiAccountID = "kimi:default"

    private let codexAuth: CodexAuthServiceProtocol
    private let kimiAuth: KimiAuthServiceProtocol

    init(
        codexAuth: CodexAuthServiceProtocol = CodexAuthService(),
        kimiAuth: KimiAuthServiceProtocol = KimiAuthService()
    ) {
        self.codexAuth = codexAuth
        self.kimiAuth = kimiAuth
    }

    func discoverAccounts() -> [MonitoredAccount] {
        var accounts: [MonitoredAccount] = []
        if codexAuth.isAvailable {
            accounts.append(MonitoredAccount(
                provider: .codex,
                id: Self.codexAccountID,
                email: codexAuth.accountEmail(),
                isPrimary: false
            ))
        }
        if kimiAuth.isAvailable {
            accounts.append(MonitoredAccount(
                provider: .kimi,
                id: Self.kimiAccountID,
                // Kimi exposes no e-mail (neither in the JWT nor in any API
                // endpoint - verified live), so the account slot shows the
                // membership tier captured on the last successful sync
                // (e.g. "Intermediate"), when one was seen.
                email: KimiAccountLabel.current(),
                isPrimary: false
            ))
        }
        return accounts
    }
}

/// Human-readable Kimi account descriptor, cached in `UserDefaults`.
///
/// Kimi's token carries only an opaque `user_id` and the API has no userinfo
/// endpoint (verified live against 14 candidate URLs), so there is no way to
/// learn the account e-mail programmatically. Two sources, in priority order:
/// 1. `customKey` - a label the user set manually (the only way to show an
///    actual e-mail). Always wins when present.
/// 2. `defaultsKey` - the membership level from the `coding/v1/usages`
///    payload (`LEVEL_INTERMEDIATE` -> "Intermediate"), written by
///    `ProfileUsageSyncService` after each successful Kimi fetch.
/// Both are read here so discovery stays offline.
enum KimiAccountLabel {
    static let defaultsKey = "kimiAccountDisplayLabel"
    static let customKey = "kimiAccountCustomLabel"

    static func current(defaults: UserDefaults = .standard) -> String? {
        if let custom = defaults.string(forKey: customKey), !custom.isEmpty {
            return custom
        }
        return defaults.string(forKey: defaultsKey)
    }

    /// Stores (or clears, on nil/empty) the user-provided account label.
    static func store(customLabel label: String?, defaults: UserDefaults = .standard) {
        guard let label, !label.isEmpty else {
            defaults.removeObject(forKey: customKey)
            return
        }
        defaults.set(label, forKey: customKey)
    }

    /// Humanizes and stores a raw membership level; nil/empty clears it.
    static func store(membershipLevel raw: String?, defaults: UserDefaults = .standard) {
        guard let raw, !raw.isEmpty else {
            defaults.removeObject(forKey: defaultsKey)
            return
        }
        let stripped = raw.hasPrefix("LEVEL_") ? String(raw.dropFirst("LEVEL_".count)) : raw
        let label = stripped
            .lowercased()
            .split(separator: "_")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
        defaults.set(label, forKey: defaultsKey)
    }
}
