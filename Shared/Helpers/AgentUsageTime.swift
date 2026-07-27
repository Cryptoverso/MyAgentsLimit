import Foundation

/// Time helpers for the Codex/Kimi usage mappers. `UsageBucket.resetsAt` is a
/// String parsed downstream by strict `ISO8601DateFormatter`s, so every
/// provider timestamp is normalized here to the plain `withInternetDateTime`
/// format (`2026-08-01T23:52:42Z`) that those parsers accept for sure.
enum AgentUsageTime {
    private static let iso8601: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let iso8601Fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// Canonical resetsAt string from epoch seconds (Codex `reset_at`).
    static func isoString(fromEpochSeconds epoch: TimeInterval) -> String {
        iso8601.string(from: Date(timeIntervalSince1970: epoch))
    }

    /// Re-emits an ISO-8601 timestamp (with or without fractional seconds, any
    /// fraction length) in the canonical no-fraction format. Returns the input
    /// unchanged when it cannot be parsed, so an unexpected-but-valid shape
    /// still reaches `UsageBucket` untouched.
    static func normalizedISO(_ raw: String) -> String {
        if let date = iso8601Fractional.date(from: raw) ?? iso8601.date(from: raw) {
            return iso8601.string(from: date)
        }
        // Some providers emit >3 fractional digits, which the fractional
        // formatter rejects. Trim to 3 and retry before giving up.
        if let dotRange = raw.range(of: "."),
           let zRange = raw.range(of: "Z", range: dotRange.upperBound..<raw.endIndex) {
            let fraction = raw[dotRange.upperBound..<zRange.lowerBound]
            if fraction.count > 3 {
                let trimmed = raw[..<dotRange.upperBound] + fraction.prefix(3) + raw[zRange.lowerBound...]
                if let date = iso8601Fractional.date(from: String(trimmed)) {
                    return iso8601.string(from: date)
                }
            }
        }
        return raw
    }
}
