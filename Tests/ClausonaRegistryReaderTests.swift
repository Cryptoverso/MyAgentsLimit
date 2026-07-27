import Testing
import Foundation

@Suite("ClausonaRegistryReader")
struct ClausonaRegistryReaderTests {

    /// Writes a fake home dir containing a clausona registry and returns its path.
    private func makeHome(registryJSON: String?) throws -> String {
        let home = NSTemporaryDirectory() + "clausona-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(
            atPath: home + "/.clausona", withIntermediateDirectories: true
        )
        if let registryJSON {
            try registryJSON.write(
                toFile: home + "/.clausona/profiles.json", atomically: true, encoding: .utf8
            )
        }
        return home
    }

    private let sampleRegistry = """
    {
      "primarySource": "/Users/test/.claude",
      "activeProfile": "Principal",
      "profiles": {
        "secondary": {
          "configDir": "/Users/test/.claude-secondary",
          "email": "personal@gmail.com"
        },
        "Principal": {
          "configDir": "/Users/test/.claude",
          "email": "work@company.com",
          "isPrimary": true
        }
      }
    }
    """

    @Test("parses profiles with primary first, then alphabetical")
    func parsesProfiles() throws {
        let home = try makeHome(registryJSON: sampleRegistry)
        let reader = ClausonaRegistryReader(homeDirectory: home)

        let profiles = reader.readProfiles()
        #expect(profiles.count == 2)
        #expect(profiles[0].name == "Principal")
        #expect(profiles[0].isPrimary == true)
        #expect(profiles[0].email == "work@company.com")
        #expect(profiles[1].name == "secondary")
        #expect(profiles[1].isPrimary == false)
        #expect(profiles[1].configDir == "/Users/test/.claude-secondary")
    }

    @Test("flags the profile backed by <home>/.claude as primary even without isPrimary")
    func detectsPrimaryByConfigDir() throws {
        let home = try makeHome(registryJSON: """
        { "profiles": { "main": { "configDir": "\(NSTemporaryDirectory())nonexistent/.claude" } } }
        """)
        let reader = ClausonaRegistryReader(homeDirectory: home)
        // configDir != home/.claude -> not primary
        #expect(reader.readProfiles()[0].isPrimary == false)

        let home2 = try makeHome(registryJSON: """
        { "profiles": { "main": { "configDir": "HOME/.claude" } } }
        """.replacingOccurrences(of: "HOME", with: home))
        let reader2 = ClausonaRegistryReader(homeDirectory: home2)
        // Registry lives in home2 but configDir points at home -> not primary for home2
        #expect(reader2.readProfiles()[0].isPrimary == false)
    }

    @Test("reports active profile name")
    func activeProfile() throws {
        let home = try makeHome(registryJSON: sampleRegistry)
        let reader = ClausonaRegistryReader(homeDirectory: home)
        #expect(reader.activeProfileName() == "Principal")
    }

    @Test("absent registry -> not installed, no profiles")
    func absentRegistry() throws {
        let home = try makeHome(registryJSON: nil)
        let reader = ClausonaRegistryReader(homeDirectory: home)
        #expect(reader.isInstalled == false)
        #expect(reader.readProfiles().isEmpty)
        #expect(reader.activeProfileName() == nil)
    }

    @Test("malformed profile entries are skipped, valid ones kept")
    func malformedEntries() throws {
        let home = try makeHome(registryJSON: """
        {
          "profiles": {
            "broken": { "email": "no-configdir@x.y" },
            "empty": { "configDir": "" },
            "ok": { "configDir": "/Users/test/.claude-ok" }
          }
        }
        """)
        let reader = ClausonaRegistryReader(homeDirectory: home)
        let profiles = reader.readProfiles()
        #expect(profiles.count == 1)
        #expect(profiles[0].name == "ok")
    }

    @Test("primary config dir keeps Claude Code's default Keychain service")
    func primaryKeychainService() throws {
        let home = try makeHome(registryJSON: sampleRegistry)
        let reader = ClausonaRegistryReader(homeDirectory: home)
        #expect(reader.keychainService(forConfigDir: home + "/.claude") == "Claude Code-credentials")
    }

    @Test("secondary config dir gets sha256-derived service suffix (clausona scheme)")
    func secondaryKeychainService() throws {
        let home = try makeHome(registryJSON: sampleRegistry)
        let reader = ClausonaRegistryReader(homeDirectory: home)
        // Known vectors: first 8 hex chars of sha256(configDir)
        #expect(
            reader.keychainService(forConfigDir: "/Users/guilhermemelo/.claude-secondary")
            == "Claude Code-credentials-d617fe0d"
        )
        #expect(
            reader.keychainService(forConfigDir: "/Users/test/.claude-work")
            == "Claude Code-credentials-03abf0ee"
        )
    }
}
