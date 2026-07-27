import Foundation

final class MockKimiAuthService: KimiAuthServiceProtocol, @unchecked Sendable {
    var _isAvailable = true
    var _accessToken = "kimi-access"
    var _error: Error?
    var validAccessTokenCallCount = 0

    var isAvailable: Bool { _isAvailable }

    func validAccessToken() async throws -> String {
        validAccessTokenCallCount += 1
        if let _error { throw _error }
        return _accessToken
    }
}
