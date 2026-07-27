import Testing
import Foundation

@Suite("ClaudeCredentials")
struct ClaudeCredentialsTests {

    private func payload(token: String = "tok-abc", expiresAtMillis: Double?) -> String {
        var oauth = "\"accessToken\": \"\(token)\""
        if let expiresAtMillis {
            oauth += ", \"expiresAt\": \(expiresAtMillis)"
        }
        return "{\"claudeAiOauth\": {\(oauth)}}"
    }

    // MARK: - Parsing

    @Test("parses token and expiry from the Claude Code payload")
    func parsesTokenAndExpiry() {
        let expiry = Date(timeIntervalSince1970: 1_784_426_401.442)
        let creds = ClaudeCredentials.parse(fromJSON: payload(expiresAtMillis: 1_784_426_401_442))

        #expect(creds?.accessToken == "tok-abc")
        #expect(abs((creds?.expiresAt ?? .distantPast).timeIntervalSince(expiry)) < 0.01)
    }

    @Test("payload without expiresAt parses with a nil expiry")
    func parsesWithoutExpiry() {
        let creds = ClaudeCredentials.parse(fromJSON: payload(expiresAtMillis: nil))

        #expect(creds?.accessToken == "tok-abc")
        #expect(creds?.expiresAt == nil)
    }

    @Test("malformed or empty payloads yield nil")
    func rejectsMalformed() {
        #expect(ClaudeCredentials.parse(fromJSON: "") == nil)
        #expect(ClaudeCredentials.parse(fromJSON: "not-json") == nil)
        #expect(ClaudeCredentials.parse(fromJSON: "{\"claudeAiOauth\": {}}") == nil)
        #expect(ClaudeCredentials.parse(fromJSON: "{\"claudeAiOauth\": {\"accessToken\": \"\"}}") == nil)
    }

    // MARK: - Expiry

    @Test("a token past its expiry is expired")
    func expiredToken() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let creds = ClaudeCredentials(accessToken: "t", expiresAt: now.addingTimeInterval(-1))

        #expect(creds.isExpired(now: now))
    }

    @Test("a token expiring within the safety margin counts as expired")
    func expiringWithinMargin() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let creds = ClaudeCredentials(accessToken: "t", expiresAt: now.addingTimeInterval(30))

        #expect(creds.isExpired(now: now, margin: 60))
        #expect(creds.isExpired(now: now, margin: 0) == false)
    }

    @Test("a comfortably live token is not expired")
    func liveToken() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let creds = ClaudeCredentials(accessToken: "t", expiresAt: now.addingTimeInterval(3600))

        #expect(creds.isExpired(now: now) == false)
    }

    /// Fail-open: a payload with no expiry must stay usable, so profiles whose
    /// credential format lacks the field keep syncing (the API stays the
    /// source of truth for those).
    @Test("a token with no declared expiry is never treated as expired")
    func noExpiryNeverExpires() {
        let creds = ClaudeCredentials(accessToken: "t", expiresAt: nil)

        #expect(creds.isExpired(now: Date(timeIntervalSince1970: 9_999_999_999)) == false)
    }
}
