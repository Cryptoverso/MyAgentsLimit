import Foundation

protocol ClausonaRegistryReaderProtocol: Sendable {
    /// True when a clausona registry exists on this machine.
    var isInstalled: Bool { get }
    /// All profiles registered in clausona. Empty when clausona is absent.
    func readProfiles() -> [ClausonaProfile]
    /// Name of the profile clausona currently marks as active, if any.
    func activeProfileName() -> String?
    /// Keychain service name holding the OAuth credentials for a config dir.
    func keychainService(forConfigDir configDir: String) -> String
}
