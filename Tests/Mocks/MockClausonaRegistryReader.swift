import Foundation

final class MockClausonaRegistryReader: ClausonaRegistryReaderProtocol, @unchecked Sendable {
    var _isInstalled = true
    var _profiles: [ClausonaProfile] = []
    var _activeProfileName: String?

    var isInstalled: Bool { _isInstalled }
    func readProfiles() -> [ClausonaProfile] { _profiles }
    func activeProfileName() -> String? { _activeProfileName }
    func keychainService(forConfigDir configDir: String) -> String { "mock-service" }
}
