import Foundation

/// Resolved Codex (ChatGPT OAuth) credentials, ready for the usage API.
struct CodexTokens: Equatable, Sendable {
    let accessToken: String
    let refreshToken: String
    /// ChatGPT account id, sent as the `ChatGPT-Account-Id` header.
    let accountID: String?
    /// Account e-mail decoded from the `id_token` JWT. Display-only.
    let email: String?
    /// ChatGPT plan type from the `id_token` (e.g. "plus", "team").
    let planType: String?
}

protocol CodexAuthServiceProtocol: Sendable {
    /// True when `~/.codex/auth.json` exists (Codex CLI signed in).
    var isAvailable: Bool { get }
    /// Account e-mail from the stored `id_token`, without any network call.
    func accountEmail() -> String?
    /// Returns a usable access token, refreshing it via the OAuth token
    /// endpoint (and persisting the rotated tokens) when expired.
    /// Throws `AgentAuthError.sessionExpired` when the refresh grant is dead.
    func validTokens() async throws -> CodexTokens
}
