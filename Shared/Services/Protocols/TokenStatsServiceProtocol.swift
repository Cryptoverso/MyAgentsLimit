import Foundation

protocol TokenStatsServiceProtocol: Sendable {
    /// Today's token totals for one Claude profile, scanning
    /// `<configDir>/projects/*.jsonl`. nil when nothing was logged today.
    func claudeStats(configDir: String) -> AccountTokenStats?
    /// Today's token totals for the Codex CLI, scanning
    /// `~/.codex/sessions/**/rollout-*.jsonl`. nil when nothing was logged today.
    func codexStats() -> AccountTokenStats?
    /// Today's token totals for the Kimi CLI, scanning
    /// `~/.kimi-code/sessions/*/agents/*/wire.jsonl`. nil when nothing was logged today.
    func kimiStats() -> AccountTokenStats?
}
