import Foundation

final class MockCodexAuthService: CodexAuthServiceProtocol, @unchecked Sendable {
    var _isAvailable = true
    var _email: String? = "codex-user@example.com"
    var _tokens: CodexTokens = CodexTokens(
        accessToken: "access",
        refreshToken: "refresh",
        accountID: "account-1",
        email: "codex-user@example.com",
        planType: "plus"
    )
    var _error: Error?
    var validTokensCallCount = 0

    var isAvailable: Bool { _isAvailable }

    func accountEmail() -> String? { _email }

    func validTokens() async throws -> CodexTokens {
        validTokensCallCount += 1
        if let _error { throw _error }
        return _tokens
    }
}
