import Foundation

/// Failures resolving a valid access token for a non-Claude agent account.
enum AgentAuthError: LocalizedError, Equatable {
    /// No credential file found (the CLI was never signed in on this machine).
    case noCredentials
    /// The stored token is expired and the refresh grant was rejected
    /// server-side (session ended). The user must sign in again in the CLI.
    case sessionExpired
    case http(Int)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .noCredentials: return "No credentials found"
        case .sessionExpired: return "Session expired - sign in again in the CLI"
        case .http(let code): return "HTTP \(code)"
        case .network(let underlying): return underlying
        }
    }
}
