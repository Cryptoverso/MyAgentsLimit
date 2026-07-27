import SwiftUI

/// "Connect account" sheet: per-provider login instructions. Account
/// discovery is automatic once the CLI is signed in (clausona for extra
/// Claude accounts), so connecting = running the agent's own login flow.
struct ConnectAccountSheet: View {
    @Environment(\.dismiss) private var dismiss

    private struct ProviderInstructions: Identifiable {
        let provider: AgentProvider
        let titleKey: String
        let bodyKey: String
        let command: String
        var id: String { provider.rawValue }
    }

    private let items: [ProviderInstructions] = [
        ProviderInstructions(
            provider: .claude,
            titleKey: "connect.claude.title",
            bodyKey: "connect.claude.body",
            command: "claude"
        ),
        ProviderInstructions(
            provider: .codex,
            titleKey: "connect.codex.title",
            bodyKey: "connect.codex.body",
            command: "codex login"
        ),
        ProviderInstructions(
            provider: .kimi,
            titleKey: "connect.kimi.title",
            bodyKey: "connect.kimi.body",
            command: "kimi login"
        ),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Text("connect.title")
                .font(DS.Typography.title1)
                .foregroundStyle(DS.Palette.textPrimary)
            Text("connect.subtitle")
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(items) { item in
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    ProviderLogo(provider: item.provider, size: 20)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text(LocalizedStringKey(item.titleKey))
                            .font(DS.Typography.body.weight(.semibold))
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text(LocalizedStringKey(item.bodyKey))
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        CommandChip(command: item.command)
                    }
                }
                .padding(DS.Spacing.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.card)
                        .fill(DS.Palette.bgPanel)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.card)
                        .stroke(DS.Palette.glassBorder, lineWidth: 1)
                )
            }

            HStack {
                Spacer()
                Button(String(localized: "connect.done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.Spacing.lg)
        .frame(width: 440)
        .background(DS.Palette.bgElevated)
    }
}

private struct CommandChip: View {
    let command: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            Text(command)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(DS.Palette.textPrimary)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10))
                    .foregroundStyle(copied ? DS.Palette.semanticSuccess : DS.Palette.textTertiary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "connect.copy"))
        }
        .padding(.horizontal, DS.Spacing.xs)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.input)
                .fill(DS.Palette.bgActive)
        )
    }
}
