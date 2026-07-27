import Foundation
import CryptoKit
import os.log

private let logger = Logger(subsystem: "com.cryptoverso.myagentslimit", category: "ClausonaRegistryReader")

/// Reads the clausona profile registry (`~/.clausona/profiles.json`) so the app
/// can monitor every Claude account configured on this machine, not just the
/// one behind the default `Claude Code-credentials` Keychain item.
///
/// Registry shape (written by clausona):
/// ```json
/// {
///   "primarySource": "/Users/me/.claude",
///   "activeProfile": "Principal",
///   "profiles": {
///     "Principal": { "configDir": "/Users/me/.claude", "email": "a@b.c", "isPrimary": true },
///     "secondary": { "configDir": "/Users/me/.claude-secondary", "email": "x@y.z" }
///   }
/// }
/// ```
///
/// Credential storage mirrors clausona's own scheme:
/// - config dir == `~/.claude` -> Keychain service `Claude Code-credentials`
/// - any other config dir      -> `Claude Code-credentials-<sha256(configDir) first 8 hex>`
///
/// When clausona is not installed the reader reports no profiles and the app
/// behaves exactly like the single-account original.
final class ClausonaRegistryReader: ClausonaRegistryReaderProtocol, @unchecked Sendable {
    static let defaultKeychainService = "Claude Code-credentials"

    private let homeDirectory: String
    private let registryPath: String

    init(homeDirectory: String? = nil) {
        let home: String
        if let homeDirectory {
            home = homeDirectory
        } else if let pw = getpwuid(getuid()) {
            home = String(cString: pw.pointee.pw_dir)
        } else {
            home = NSHomeDirectory()
        }
        self.homeDirectory = home
        self.registryPath = home + "/.clausona/profiles.json"
    }

    var isInstalled: Bool {
        FileManager.default.fileExists(atPath: registryPath)
    }

    func readProfiles() -> [ClausonaProfile] {
        guard let registry = loadRegistry(),
              let entries = registry["profiles"] as? [String: Any] else {
            return []
        }

        let primaryDir = homeDirectory + "/.claude"
        var profiles: [ClausonaProfile] = []
        for (name, value) in entries {
            guard let entry = value as? [String: Any],
                  let configDir = entry["configDir"] as? String, !configDir.isEmpty else {
                logger.info("Skipping malformed clausona profile entry '\(name, privacy: .public)'")
                continue
            }
            let explicitPrimary = entry["isPrimary"] as? Bool ?? false
            profiles.append(ClausonaProfile(
                name: name,
                configDir: configDir,
                email: entry["email"] as? String,
                isPrimary: explicitPrimary || configDir == primaryDir
            ))
        }
        // Stable order: primary first, then alphabetical - keeps the widget
        // picker and sync order deterministic across runs.
        return profiles.sorted {
            if $0.isPrimary != $1.isPrimary { return $0.isPrimary }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func activeProfileName() -> String? {
        loadRegistry()?["activeProfile"] as? String
    }

    /// Mirrors clausona's `keychainServiceForConfigDir`: the primary dir keeps
    /// Claude Code's default service name; every other profile gets a suffix
    /// derived from the sha256 of its config dir path (first 8 hex chars).
    func keychainService(forConfigDir configDir: String) -> String {
        if configDir == homeDirectory + "/.claude" {
            return Self.defaultKeychainService
        }
        let digest = SHA256.hash(data: Data(configDir.utf8))
        let hash = digest.map { String(format: "%02x", $0) }.joined().prefix(8)
        return "\(Self.defaultKeychainService)-\(hash)"
    }

    private func loadRegistry() -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: registryPath) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
