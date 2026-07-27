import SwiftUI

/// A provider's real logo, rendered bare (no container tile) as requested
/// for the rebrand. Used by the sidebar account rows, the Overview rows,
/// pickers and sheets.
struct ProviderLogo: View {
    let provider: AgentProvider
    var size: CGFloat = 18

    var body: some View {
        Image(provider.logoAssetName)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}

/// The rebrand primary sidebar: spaces nav (Overview / History / Settings),
/// the account list grouped by vendor, and a small footer. Replaces the old
/// TopPillsNav + AccountSwitcher combination.
struct AppSidebar: View {
    @Binding var selectedSpace: AppSpace
    @Binding var selectedSettingsSection: SettingsSection
    /// Account currently shown in the detail screen (nil = Overview grid).
    @Binding var detailAccount: SharedProfileMeta?

    @ObservedObject var accountsStore: AccountsOverviewStore
    @EnvironmentObject private var usageStore: UsageStore

    @State private var showConnectSheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            navSection
                .padding(.top, DS.Spacing.sm)

            accountsSection
                .padding(.top, DS.Spacing.md)

            Spacer(minLength: DS.Spacing.sm)

            footer
        }
        .padding(.horizontal, DS.Spacing.xs)
        .padding(.bottom, DS.Spacing.sm)
        .frame(maxHeight: .infinity)
        .background(DS.Palette.bgBase.opacity(0.72))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(DS.Palette.glassBorder)
                .frame(width: 1)
        }
        .sheet(isPresented: $showConnectSheet) {
            ConnectAccountSheet()
        }
    }

    // MARK: - Spaces nav

    private var navSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(AppSpace.allCases, id: \.self) { space in
                SidebarNavRow(
                    space: space,
                    isSelected: selectedSpace == space && detailAccount == nil
                ) {
                    detailAccount = nil
                    selectedSpace = space
                }
            }
        }
    }

    // MARK: - Accounts

    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack {
                Text("sidebar.accounts")
                    .font(DS.Typography.micro)
                    .tracking(1.2)
                    .foregroundStyle(DS.Palette.textTertiary)
                Spacer()
                Button {
                    showConnectSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(DS.Palette.glassFillHi))
                }
                .buttonStyle(.plain)
                .help(String(localized: "sidebar.accounts.connect"))
            }
            .padding(.horizontal, DS.Spacing.xs)

            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    ForEach(accountsStore.groupedRows, id: \.provider) { group in
                        Text(group.provider.vendorName.uppercased())
                            .font(DS.Typography.micro)
                            .tracking(1.0)
                            .foregroundStyle(DS.Palette.textTertiary.opacity(0.8))
                            .padding(.horizontal, DS.Spacing.xs)
                            .padding(.top, DS.Spacing.xxs)

                        if group.rows.isEmpty {
                            SidebarDisconnectedRow(provider: group.provider) {
                                showConnectSheet = true
                            }
                        } else {
                            ForEach(group.rows) { row in
                                SidebarAccountRow(
                                    row: row,
                                    isSelected: detailAccount?.name == row.meta.name && selectedSpace == .monitoring
                                ) {
                                    usageStore.selectAccount(row.meta)
                                    detailAccount = row.meta
                                    selectedSpace = .monitoring
                                }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Rectangle()
                .fill(DS.Palette.glassBorder)
                .frame(height: 1)

            Link(destination: URL(string: "https://github.com/Cryptoverso/MyAgentsLimit")!) {
                HStack(spacing: DS.Spacing.xs) {
                    Image(systemName: "star")
                        .font(.system(size: 11))
                    Text("sidebar.footer.github")
                        .font(DS.Typography.label)
                }
                .foregroundStyle(DS.Palette.textSecondary)
                .padding(.horizontal, DS.Spacing.xs)
            }
            .buttonStyle(.plain)

            // Jumps to the menu bar settings section (bar style, pinned
            // metrics, countdown) - the "menu bar widget" the rebrand spec
            // references.
            Button {
                NotificationCenter.default.post(
                    name: .navigateToSection,
                    object: nil,
                    userInfo: ["section": "settings.display"]
                )
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    Image(systemName: "menubar.rectangle")
                        .font(.system(size: 11))
                    Text("sidebar.footer.menubar")
                        .font(DS.Typography.label)
                }
                .foregroundStyle(DS.Palette.textSecondary)
                .padding(.horizontal, DS.Spacing.xs)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Rows

private struct SidebarNavRow: View {
    let space: AppSpace
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: space.iconName)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)
                Text(space.label)
                    .font(.system(size: 13.5, weight: .medium))
                Spacer()
            }
            // Active nav item: ember text on ember tint (rebrand.html .nav-item.active)
            .foregroundStyle(isSelected ? DS.Palette.accentStats : (hovering ? DS.Palette.textPrimary : DS.Palette.textSecondary))
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.small)
                    .fill(isSelected
                          ? DS.Palette.accentStats.opacity(0.14)
                          : (hovering ? DS.Palette.glassFill : .clear))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct SidebarAccountRow: View {
    let row: AccountOverviewRow
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                ProviderLogo(provider: row.meta.agentProvider, size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.meta.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(row.meta.email ?? row.meta.name)
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if let weekly = row.weeklyPct {
                    Text("\(Int(weekly))%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                Circle()
                    .fill(healthColor)
                    .frame(width: 6, height: 6)
                    .shadow(color: healthColor.opacity(0.5), radius: 3)
            }
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.small)
                    .fill(isSelected
                          ? DS.Palette.bgOverlay
                          : (hovering ? DS.Palette.glassFill : .clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.small)
                    .stroke(isSelected ? DS.Palette.glassBorderHi : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var healthColor: Color {
        switch row.health {
        case .healthy: return DS.Palette.semanticSuccess
        case .attention: return DS.Palette.semanticWarning
        case .critical: return DS.Palette.semanticError
        case .unknown: return DS.Palette.textTertiary.opacity(0.5)
        }
    }
}

private struct SidebarDisconnectedRow: View {
    let provider: AgentProvider
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                ProviderLogo(provider: provider, size: 18)
                    .saturation(0.2)
                    .opacity(0.6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.Palette.textSecondary)
                    Text("sidebar.account.notconnected")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                Spacer(minLength: 4)
                Circle()
                    .fill(DS.Palette.textTertiary.opacity(0.4))
                    .frame(width: 6, height: 6)
            }
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
    }
}
