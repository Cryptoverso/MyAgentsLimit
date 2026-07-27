import SwiftUI
import AppKit

/// Provider-specific reauthorization sheet, opened from the auth banner on
/// the agent detail screen. Unlike the generic "Connect an account" sheet,
/// this one is about ONE dead account and offers the real action: open
/// Terminal with the provider's login command ready to run.
struct ReauthorizeSheet: View {
    let account: SharedProfileMeta

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var terminalError = false

    private var provider: AgentProvider { account.agentProvider }

    /// The CLI command that starts this provider's sign-in flow. Secondary
    /// clausona profiles authenticate through clausona itself (per the
    /// ProfileUsageSyncService log hints: `clausona login <profile>`).
    private var loginCommand: String {
        switch provider {
        case .claude:
            return account.isPrimary ? "claude" : "clausona login \(account.name)"
        case .codex:
            return "codex login"
        case .kimi:
            return "kimi login"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.sm) {
                ProviderLogo(provider: provider, size: 22)
                Text(String(format: String(localized: "reauth.title"), provider.displayName))
                    .font(DS.Typography.title1)
                    .foregroundStyle(DS.Palette.textPrimary)
            }

            Text(String(localized: "reauth.body"))
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: DS.Spacing.xs) {
                Text(loginCommand)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(DS.Palette.textPrimary)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(loginCommand, forType: .string)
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
            .padding(.horizontal, DS.Spacing.sm)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.input)
                    .fill(DS.Palette.bgActive)
            )

            if terminalError {
                Text("reauth.terminalError")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.semanticWarning)
            }

            HStack {
                Spacer()
                Button(String(localized: "connect.done")) { dismiss() }
                Button {
                    openTerminalWithLogin()
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: "terminal")
                            .font(.system(size: 11, weight: .semibold))
                        Text("reauth.openTerminal")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Spacing.md)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.small)
                            .fill(DS.Palette.brandPrimary)
                    )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.Spacing.lg)
        .frame(width: 420)
        .background(DS.Palette.bgElevated)
    }

    /// Opens Terminal with the provider's login command typed and ready.
    /// The CLI's own flow takes over from there (browser device-code for
    /// Codex/Kimi, interactive sign-in for Claude). macOS may ask once for
    /// permission to control Terminal.
    private func openTerminalWithLogin() {
        let escaped = loginCommand.replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if error != nil {
            terminalError = true
        } else {
            dismiss()
        }
    }
}
