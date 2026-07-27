import Foundation

final class MockTokenStatsService: TokenStatsServiceProtocol, @unchecked Sendable {
    var _claudeStats: AccountTokenStats?
    var _codexStats: AccountTokenStats?
    var _kimiStats: AccountTokenStats?
    var claudeCallCount = 0
    var codexCallCount = 0
    var kimiCallCount = 0

    func claudeStats(configDir: String) -> AccountTokenStats? {
        claudeCallCount += 1
        return _claudeStats
    }

    func codexStats() -> AccountTokenStats? {
        codexCallCount += 1
        return _codexStats
    }

    func kimiStats() -> AccountTokenStats? {
        kimiCallCount += 1
        return _kimiStats
    }
}
