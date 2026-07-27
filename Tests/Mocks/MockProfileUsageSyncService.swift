import Foundation

final class MockProfileUsageSyncService: ProfileUsageSyncServiceProtocol, @unchecked Sendable {
    var syncCallCount = 0
    var stubbedResult = false
    var lastProxyConfig: ProxyConfig?
    var lastSyncInterval: TimeInterval?

    func setProxyConfig(_ config: ProxyConfig?) async {
        lastProxyConfig = config
    }

    func setSyncInterval(_ interval: TimeInterval) async {
        lastSyncInterval = interval
    }

    @discardableResult
    func syncAllProfiles(force: Bool) async -> Bool {
        syncCallCount += 1
        return stubbedResult
    }
}
