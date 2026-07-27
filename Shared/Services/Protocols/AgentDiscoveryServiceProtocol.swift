import Foundation

protocol AgentDiscoveryServiceProtocol: Sendable {
    /// Auto-detects the non-Claude agents signed in on this machine
    /// (Codex CLI, Kimi Code CLI) and returns one account per agent found.
    /// Claude accounts are discovered separately via the clausona registry.
    func discoverAccounts() -> [MonitoredAccount]
}
