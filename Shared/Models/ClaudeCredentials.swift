import Foundation

/// An OAuth credential payload as Claude Code stores it (Keychain item or
/// `<configDir>/.credentials.json`), carrying the expiry alongside the token.
///
/// The expiry matters for clausona secondary profiles: their access token is
/// only refreshed while Claude Code actually runs under that profile, so an
/// idle profile's token goes stale and every request against it returns 401.
/// Reading `expiresAt` lets the sync skip those requests entirely instead of
/// hammering the usage endpoint until it rate-limits the account.
struct ClaudeCredentials: Equatable, Sendable {
    let accessToken: String
    /// Absolute expiry from the payload. nil when the payload omits it, in
    /// which case the token is treated as usable (fail-open: the API remains
    /// the source of truth).
    let expiresAt: Date?

    /// True when the payload says the token is already expired. The margin
    /// avoids firing a request with a token that expires mid-flight.
    func isExpired(now: Date = Date(), margin: TimeInterval = 60) -> Bool {
        guard let expiresAt else { return false }
        return now.addingTimeInterval(margin) >= expiresAt
    }

    /// Parses the `claudeAiOauth` object out of a credential JSON payload.
    /// Pure function so it is testable without touching the Keychain or disk.
    /// `expiresAt` is milliseconds since the Unix epoch in Claude Code's format.
    static func parse(fromJSON raw: String) -> ClaudeCredentials? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return parse(fromJSON: data)
    }

    static func parse(fromJSON data: Data) -> ClaudeCredentials? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = obj["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String,
              !token.isEmpty else {
            return nil
        }
        let expiry = (oauth["expiresAt"] as? Double).map {
            Date(timeIntervalSince1970: $0 / 1000)
        }
        return ClaudeCredentials(accessToken: token, expiresAt: expiry)
    }
}
