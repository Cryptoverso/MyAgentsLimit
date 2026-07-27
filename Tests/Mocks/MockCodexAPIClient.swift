import Foundation

final class MockCodexAPIClient: CodexAPIClientProtocol, @unchecked Sendable {
    var _usage: UsageResponse = UsageResponse(
        fiveHour: UsageBucket(utilization: 12, resetsAt: "2026-07-26T12:00:00Z"),
        sevenDay: UsageBucket(utilization: 34, resetsAt: "2026-07-30T00:00:00Z")
    )
    var _error: Error?
    var fetchUsageCallCount = 0
    var lastAccessToken: String?
    var lastAccountID: String?

    func fetchUsage(accessToken: String, accountID: String?, proxyConfig: ProxyConfig?) async throws -> UsageResponse {
        fetchUsageCallCount += 1
        lastAccessToken = accessToken
        lastAccountID = accountID
        if let _error { throw _error }
        return _usage
    }
}
