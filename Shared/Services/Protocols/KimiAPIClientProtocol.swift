import Foundation

protocol KimiAPIClientProtocol: Sendable {
    /// Membership level (e.g. "LEVEL_INTERMEDIATE") seen in the most recent
    /// successful `fetchUsage` response. Kimi exposes no e-mail anywhere, so
    /// this is the only account descriptor the API offers - surfaced as the
    /// account label in pickers/badges.
    var lastMembershipLevel: String? { get }

    /// Fetches the Kimi Code quota windows and adapts them into the shared
    /// `UsageResponse` model (300-minute window -> `fiveHour`, overall quota
    /// -> `sevenDay`) so every existing view renders it unchanged.
    func fetchUsage(accessToken: String, proxyConfig: ProxyConfig?) async throws -> UsageResponse
}
