import Testing
import Foundation

@Suite("AgentProviderModels")
struct AgentProviderModelsTests {

    @Test("pickerLabel formats provider - account")
    func pickerLabelFormats() {
        let codex = SharedProfileMeta(name: "codex:default", email: "user@gmail.com", isPrimary: false, provider: "codex")
        #expect(codex.pickerLabel == "Codex - user@gmail.com")

        let kimi = SharedProfileMeta(name: "kimi:default", email: nil, isPrimary: false, provider: "kimi")
        #expect(kimi.pickerLabel == "Kimi")

        let claude = SharedProfileMeta(name: "Principal", email: "work@company.com", isPrimary: true)
        #expect(claude.pickerLabel == "Claude - work@company.com")

        // Claude profile without email falls back to the profile name
        let unnamed = SharedProfileMeta(name: "secondary", email: nil, isPrimary: false)
        #expect(unnamed.pickerLabel == "Claude - secondary")
    }

    @Test("agentProvider defaults to claude when provider is nil or unknown")
    func agentProviderDefault() {
        #expect(SharedProfileMeta(name: "a", email: nil, isPrimary: true).agentProvider == .claude)
        #expect(SharedProfileMeta(name: "a", email: nil, isPrimary: true, provider: "bogus").agentProvider == .claude)
        #expect(SharedProfileMeta(name: "a", email: nil, isPrimary: false, provider: "kimi").agentProvider == .kimi)
    }

    @Test("decodes legacy shared JSON without the provider key")
    func decodesWithoutProvider() throws {
        let json = #"{"name":"Principal","email":"a@b.c","isPrimary":true}"#
        let meta = try JSONDecoder().decode(SharedProfileMeta.self, from: Data(json.utf8))
        #expect(meta.provider == nil)
        #expect(meta.agentProvider == .claude)
        #expect(meta.pickerLabel == "Claude - a@b.c")
    }

    @Test("MonitoredAccount meta carries the provider raw value")
    func monitoredAccountMeta() {
        let account = MonitoredAccount(provider: .kimi, id: "kimi:default", email: nil, isPrimary: false)
        #expect(account.meta.provider == "kimi")
        #expect(account.meta.name == "kimi:default")
        #expect(account.pickerLabel == "Kimi")
    }

    @Test("provider display names and assets are stable")
    func providerIdentity() {
        #expect(AgentProvider.claude.displayName == "Claude")
        #expect(AgentProvider.codex.displayName == "Codex")
        #expect(AgentProvider.kimi.displayName == "Kimi")
        #expect(AgentProvider.claude.logoAssetName == "LogoClaude")
        #expect(AgentProvider.codex.logoAssetName == "LogoCodex")
        #expect(AgentProvider.kimi.logoAssetName == "LogoKimi")
    }
}
