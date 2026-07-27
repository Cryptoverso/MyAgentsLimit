import Foundation

protocol CodexAPIClientProtocol: Sendable {
    /// Fetches the Codex/ChatGPT rate-limit windows and adapts them into the
    /// shared `UsageResponse` model (primary window -> `fiveHour`, secondary
    /// window -> `sevenDay`) so every existing view renders it unchanged.
    func fetchUsage(accessToken: String, accountID: String?, proxyConfig: ProxyConfig?) async throws -> UsageResponse
}
