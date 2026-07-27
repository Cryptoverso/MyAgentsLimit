import Foundation

protocol KimiAuthServiceProtocol: Sendable {
    /// True when `~/.kimi-code/credentials/kimi-code.json` exists.
    var isAvailable: Bool { get }
    /// Returns a usable access token, refreshing it via the OAuth token
    /// endpoint (and persisting the rotated tokens) when expired.
    /// Throws `AgentAuthError.sessionExpired` when the refresh grant is dead.
    func validAccessToken() async throws -> String
}
