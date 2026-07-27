import Foundation

protocol ProfileUsageSyncServiceProtocol: Sendable {
    /// Proxy used for the per-profile usage requests (mirrors the main flow).
    func setProxyConfig(_ config: ProxyConfig?) async
    /// Minimum time between full sync cycles, mirrored from the user's
    /// configured "Refresh interval" setting so every clausona account shares
    /// the exact same tick instead of a separate hardcoded cadence.
    func setSyncInterval(_ interval: TimeInterval) async
    /// Discovers clausona profiles and refreshes each one's usage snapshot in
    /// the shared file. Self-throttled unless `force`. Returns true when at
    /// least one profile snapshot was updated (callers reload widgets then).
    @discardableResult
    func syncAllProfiles(force: Bool) async -> Bool
}
