import Foundation

final class MockKimiAPIClient: KimiAPIClientProtocol, @unchecked Sendable {
    var _usage: UsageResponse = UsageResponse(
        fiveHour: UsageBucket(utilization: 18, resetsAt: "2026-07-26T09:52:42Z"),
        sevenDay: UsageBucket(utilization: 24, resetsAt: "2026-08-01T23:52:42Z")
    )
    var _error: Error?
    var fetchUsageCallCount = 0
    var lastAccessToken: String?
    var lastMembershipLevel: String?

    func fetchUsage(accessToken: String, proxyConfig: ProxyConfig?) async throws -> UsageResponse {
        fetchUsageCallCount += 1
        lastAccessToken = accessToken
        if let _error { throw _error }
        return _usage
    }
}
