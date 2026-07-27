import Foundation

/// One AI coding agent the app can monitor. Drives per-provider logo/name in
/// the account pickers (dashboard switcher, widget configuration) and the
/// namespacing of per-account usage snapshots in the shared JSON.
enum AgentProvider: String, Codable, Sendable, CaseIterable {
    case claude, codex, kimi

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .kimi: return "Kimi"
        }
    }

    /// Vendor name used as the group header in account lists (sidebar,
    /// pickers): CLAUDE / OPENAI / MOONSHOT.
    var vendorName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "OpenAI"
        case .kimi: return "Moonshot"
        }
    }

    /// Asset catalog image with the provider glyph (see App/Assets.xcassets).
    var logoAssetName: String {
        switch self {
        case .claude: return "LogoClaude"
        case .codex: return "LogoCodex"
        case .kimi: return "LogoKimi"
        }
    }

    /// SF Symbol used whenever the asset catalog image is unavailable
    /// (e.g. older widget builds rendering a newer shared JSON).
    var fallbackSymbol: String {
        switch self {
        case .claude: return "sparkle"
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .kimi: return "moon.stars"
        }
    }
}

/// A single monitorable account on this machine, across every supported
/// agent. Claude accounts come from the clausona registry (or the default
/// Keychain identity); Codex/Kimi accounts are auto-discovered from their
/// CLI credential files.
struct MonitoredAccount: Equatable, Sendable, Identifiable {
    let provider: AgentProvider
    /// Storage key used in the shared JSON `profileUsages` map. Claude keeps
    /// the bare clausona profile name (backward compatible with existing
    /// caches and widget configurations); other providers are namespaced
    /// (`codex:default`, `kimi:default`) so they can never collide with a
    /// clausona profile name.
    let id: String
    /// Account e-mail when the provider exposes it (clausona registry, Codex
    /// `id_token` claim). Display-only.
    let email: String?
    /// True only for the primary Claude profile, whose fetch is owned by the
    /// main UsageStore flow (never fetched independently - see
    /// ProfileUsageSyncService).
    let isPrimary: Bool

    var meta: SharedProfileMeta {
        SharedProfileMeta(name: id, email: email, isPrimary: isPrimary, provider: provider.rawValue)
    }

    /// Picker label in the `{Provider} - {account}` format, e.g.
    /// `Kimi - user@gmail.com`. Falls back to the bare provider name when the
    /// account is unknown, and to the raw id for unnamed clausona profiles.
    var pickerLabel: String {
        let account = email ?? (provider == .claude ? id : nil)
        guard let account, !account.isEmpty else { return provider.displayName }
        return "\(provider.displayName) - \(account)"
    }
}
