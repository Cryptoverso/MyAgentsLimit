import Testing
import Foundation

@Suite("AgentDiscovery", .serialized)
struct AgentDiscoveryTests {

    /// Creates a fake home dir; returns its path.
    private func makeHome() throws -> String {
        let home = NSTemporaryDirectory() + "agent-discovery-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        return home
    }

    private func write(_ content: String, at path: String) throws {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        try content.write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// Unsigned JWT with the given payload dict - enough for JWTPayload.
    private func fakeJWT(_ payload: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: payload)
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "header.\(b64).sig"
    }

    @Test("empty home discovers no accounts")
    func emptyHome() throws {
        let home = try makeHome()
        let discovery = AgentDiscoveryService(
            codexAuth: CodexAuthService(homeDirectory: home),
            kimiAuth: KimiAuthService(homeDirectory: home)
        )
        #expect(discovery.discoverAccounts().isEmpty)
    }

    @Test("codex auth.json yields a codex account with the id_token email")
    func codexAccount() throws {
        let home = try makeHome()
        let idToken = fakeJWT(["email": "codex-user@example.com", "exp": 9999999999.0])
        try write("""
        {"auth_mode":"chatgpt","tokens":{"id_token":"\(idToken)","access_token":"a","refresh_token":"r","account_id":"acc-1"}}
        """, at: home + "/.codex/auth.json")

        let discovery = AgentDiscoveryService(
            codexAuth: CodexAuthService(homeDirectory: home),
            kimiAuth: KimiAuthService(homeDirectory: home)
        )
        let accounts = discovery.discoverAccounts()
        #expect(accounts.count == 1)
        #expect(accounts[0].provider == .codex)
        #expect(accounts[0].id == "codex:default")
        #expect(accounts[0].email == "codex-user@example.com")
        #expect(accounts[0].isPrimary == false)
        #expect(accounts[0].pickerLabel == "Codex - codex-user@example.com")
    }

    @Test("kimi credentials file yields a kimi account without email")
    func kimiAccount() throws {
        // Ensure no label cached by a previous test/run leaks in.
        KimiAccountLabel.store(membershipLevel: nil)
        KimiAccountLabel.store(customLabel: nil)
        defer {
            KimiAccountLabel.store(membershipLevel: nil)
            KimiAccountLabel.store(customLabel: nil)
        }
        let home = try makeHome()
        try write("""
        {"access_token":"a","refresh_token":"r","expires_at":9999999999,"scope":"kimi-code","token_type":"Bearer"}
        """, at: home + "/.kimi-code/credentials/kimi-code.json")

        let discovery = AgentDiscoveryService(
            codexAuth: CodexAuthService(homeDirectory: home),
            kimiAuth: KimiAuthService(homeDirectory: home)
        )
        let accounts = discovery.discoverAccounts()
        #expect(accounts.count == 1)
        #expect(accounts[0].provider == .kimi)
        #expect(accounts[0].id == "kimi:default")
        #expect(accounts[0].email == nil)
        #expect(accounts[0].pickerLabel == "Kimi")
    }

    @Test("both CLIs installed yield both accounts")
    func bothAgents() throws {
        let home = try makeHome()
        try write(#"{"tokens":{"access_token":"a","refresh_token":"r"}}"#, at: home + "/.codex/auth.json")
        try write(#"{"access_token":"a","refresh_token":"r","expires_at":9999999999}"#, at: home + "/.kimi-code/credentials/kimi-code.json")

        let discovery = AgentDiscoveryService(
            codexAuth: CodexAuthService(homeDirectory: home),
            kimiAuth: KimiAuthService(homeDirectory: home)
        )
        #expect(discovery.discoverAccounts().map(\.provider) == [.codex, .kimi])
    }

    @Test("kimi membership level humanizes into the account label")
    func kimiMembershipLabel() throws {
        // Isolated suite defaults: never touches UserDefaults.standard.
        let defaults = try #require(UserDefaults(suiteName: "kimi-label-" + UUID().uuidString))
        KimiAccountLabel.store(membershipLevel: "LEVEL_INTERMEDIATE", defaults: defaults)
        #expect(KimiAccountLabel.current(defaults: defaults) == "Intermediate")
        KimiAccountLabel.store(membershipLevel: "LEVEL_BASIC", defaults: defaults)
        #expect(KimiAccountLabel.current(defaults: defaults) == "Basic")
        KimiAccountLabel.store(membershipLevel: nil, defaults: defaults)
        #expect(KimiAccountLabel.current(defaults: defaults) == nil)
    }

    @Test("custom kimi label wins over the cached membership tier")
    func kimiCustomLabelPriority() throws {
        let defaults = try #require(UserDefaults(suiteName: "kimi-label-" + UUID().uuidString))
        KimiAccountLabel.store(membershipLevel: "LEVEL_INTERMEDIATE", defaults: defaults)
        KimiAccountLabel.store(customLabel: "me@example.com", defaults: defaults)
        #expect(KimiAccountLabel.current(defaults: defaults) == "me@example.com")
        KimiAccountLabel.store(customLabel: nil, defaults: defaults)
        #expect(KimiAccountLabel.current(defaults: defaults) == "Intermediate")
    }

    @Test("kimi discovery shows the cached membership label when present")
    func kimiAccountWithMembership() throws {
        KimiAccountLabel.store(membershipLevel: "LEVEL_INTERMEDIATE")
        defer { KimiAccountLabel.store(membershipLevel: nil) }
        let home = try makeHome()
        try write("""
        {"access_token":"a","refresh_token":"r","expires_at":9999999999,"scope":"kimi-code","token_type":"Bearer"}
        """, at: home + "/.kimi-code/credentials/kimi-code.json")

        let discovery = AgentDiscoveryService(
            codexAuth: CodexAuthService(homeDirectory: home),
            kimiAuth: KimiAuthService(homeDirectory: home)
        )
        let accounts = discovery.discoverAccounts()
        #expect(accounts.count == 1)
        #expect(accounts[0].email == "Intermediate")
        #expect(accounts[0].pickerLabel == "Kimi - Intermediate")
    }
}
