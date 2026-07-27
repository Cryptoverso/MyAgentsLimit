import Foundation

/// One Claude Code profile managed by clausona (https://github.com/…/clausona),
/// the multi-account profile manager. Discovered from `~/.clausona/profiles.json`.
struct ClausonaProfile: Equatable, Identifiable, Sendable {
    /// Profile name as registered in clausona (e.g. "Principal", "secondary").
    let name: String
    /// Absolute path of the profile's Claude config dir (e.g. `~/.claude-secondary`).
    let configDir: String
    /// Account e-mail when clausona recorded it. Display-only.
    let email: String?
    /// True for the profile backed by the canonical `~/.claude` dir.
    let isPrimary: Bool

    var id: String { name }
}

/// Lightweight profile descriptor persisted in the shared JSON so the
/// (sandboxed) widget process can offer the account picker without reading
/// `~/.clausona` itself.
struct SharedProfileMeta: Codable, Equatable, Sendable {
    let name: String
    let email: String?
    let isPrimary: Bool
    /// Raw value of `AgentProvider`. Optional so shared JSON written by older
    /// app builds (and read by older widget builds) keeps decoding cleanly;
    /// nil always means Claude, the original single-provider behaviour.
    let provider: String?

    init(name: String, email: String?, isPrimary: Bool, provider: String? = nil) {
        self.name = name
        self.email = email
        self.isPrimary = isPrimary
        self.provider = provider
    }

    var agentProvider: AgentProvider {
        provider.flatMap(AgentProvider.init(rawValue:)) ?? .claude
    }

    /// Picker label in the `{Provider} - {account}` format, e.g.
    /// `Kimi - user@gmail.com`. Falls back to the bare provider name when the
    /// account is unknown, and to the raw name for unnamed clausona profiles.
    var pickerLabel: String {
        let agent = agentProvider
        let account = email ?? (agent == .claude ? name : nil)
        guard let account, !account.isEmpty else { return agent.displayName }
        return "\(agent.displayName) - \(account)"
    }

    /// Short row title for account lists (sidebar, Overview, switcher):
    /// Claude accounts are only distinguishable by their clausona profile
    /// name (three "Claude" rows are useless), agents use the display name.
    var displayTitle: String {
        agentProvider == .claude ? name : agentProvider.displayName
    }
}
