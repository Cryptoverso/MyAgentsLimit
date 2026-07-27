import Foundation

/// Per-account local token usage for the current calendar day, aggregated
/// from each agent CLI's own session logs (no network):
/// - Claude: `<configDir>/projects/*.jsonl` assistant usage events.
/// - Codex: `~/.codex/sessions/**/rollout-*.jsonl` `token_count` events
///   (cumulative per session; today's share is the delta across midnight).
/// - Kimi: `~/.kimi-code/sessions/*/agents/*/wire.jsonl` `usage.record` lines.
///
/// Written into the shared JSON by the main app (desandboxed); the sandboxed
/// widget only reads it. `inputTokens` follows each CLI's own `/usage`
/// convention: fresh input + cache creation + cache reads.
struct AccountTokenStats: Codable, Equatable, Sendable {
    /// Last model seen in today's logs (raw string, e.g. "kimi-code/k3",
    /// "gpt-5.3-codex", "claude-opus-4-5").
    let model: String?
    let inputTokens: Int
    let outputTokens: Int
    /// Start of the local calendar day the totals cover - lets readers drop
    /// stats from a previous day instead of showing stale numbers.
    let dayStart: Date

    /// Model name shortened for tight footers: the last path component
    /// ("kimi-code/k3" -> "k3"); names without "/" pass through unchanged.
    var shortModelName: String? {
        guard let model else { return nil }
        return model.split(separator: "/").last.map(String.init) ?? model
    }

    /// True when these totals belong to the current local calendar day.
    var isFromToday: Bool {
        Calendar.current.isDateInToday(dayStart)
    }
}
