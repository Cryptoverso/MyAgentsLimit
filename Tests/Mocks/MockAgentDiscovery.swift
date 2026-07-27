import Foundation

final class MockAgentDiscovery: AgentDiscoveryServiceProtocol, @unchecked Sendable {
    var _accounts: [MonitoredAccount] = []
    var discoverCallCount = 0

    func discoverAccounts() -> [MonitoredAccount] {
        discoverCallCount += 1
        return _accounts
    }
}
