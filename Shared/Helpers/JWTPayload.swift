import Foundation

/// Minimal JWT payload reader (no signature verification - the tokens are
/// read straight from the provider's own credential files and used only for
/// local metadata like `email`, `exp` and `client_id`). Pure function so it
/// is testable without touching disk.
enum JWTPayload {
    static func decode(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder != 0 { base64 += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// `exp` claim as a Date, when present.
    static func expiry(_ jwt: String) -> Date? {
        guard let exp = decode(jwt)?["exp"] as? TimeInterval else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    /// True when the token carries an `exp` already in the past. A token
    /// without a parsable `exp` is treated as usable (fail-open: the API
    /// remains the source of truth), mirroring `ClaudeCredentials.isExpired`.
    static func isExpired(_ jwt: String, now: Date = Date(), margin: TimeInterval = 60) -> Bool {
        guard let exp = expiry(jwt) else { return false }
        return now.addingTimeInterval(margin) >= exp
    }
}
