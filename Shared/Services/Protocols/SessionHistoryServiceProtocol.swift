import Foundation

/// Reads the local session logs of the supported agent CLIs (Claude under
/// `<configDir>/projects/**/*.jsonl`, Codex rollouts, Kimi wire logs) and
/// produces aggregated history buckets. Implementations must be cancellable
/// and persist a cache so the repeated UI-driven loads stay cheap.
protocol SessionHistoryServiceProtocol: Sendable {
    /// Loads buckets covering the requested range, restricted to the logs
    /// selected by `scope`. Implementations should honour
    /// `Task.checkCancellation()` so a fast range switch doesn't waste CPU on
    /// an obsolete scan.
    func loadHistory(range: HistoryRange, scope: HistoryScope) async throws -> [HistoryBucket]

    /// Loads the equivalent previous-period total active tokens (used by the
    /// hero delta). Returns 0 if there is no data older than the current
    /// range start.
    func loadPreviousPeriodActiveTokens(range: HistoryRange, scope: HistoryScope) async throws -> Int
}

extension SessionHistoryServiceProtocol {
    /// Original account-less entry point. Kept for consumers written before
    /// per-account scoping existed (e.g. `MonitoringInsightsStore`): scans
    /// Claude only, on the primary `~/.claude` config dir.
    func loadHistory(range: HistoryRange) async throws -> [HistoryBucket] {
        try await loadHistory(range: range, scope: .claude(configDirs: []))
    }

    func loadPreviousPeriodActiveTokens(range: HistoryRange) async throws -> Int {
        try await loadPreviousPeriodActiveTokens(range: range, scope: .claude(configDirs: []))
    }
}
