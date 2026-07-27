import SwiftUI

/// Overview ("Monitoramento") — every connected account at a glance: session
/// and weekly bars, health status, and a chevron into the per-agent detail
/// screen. Providers with no connected account show a connect row instead.
struct OverviewView: View {
    @ObservedObject var accountsStore: AccountsOverviewStore
    /// Opens the detail screen for the tapped account.
    let onSelectAccount: (SharedProfileMeta) -> Void

    @EnvironmentObject private var usageStore: UsageStore
    @State private var showConnectSheet = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                header
                accountRows
                footerHint
            }
            .padding(DS.Spacing.lg)
        }
        .scrollIndicators(.never)
        .sheet(isPresented: $showConnectSheet) {
            ConnectAccountSheet()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("overview.title")
                .font(.system(size: 22, weight: .medium, design: .serif))
                .foregroundStyle(DS.Palette.textPrimary)
            Spacer()
            Text(accountsSummary)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.textTertiary)
            Button {
                Task { await usageStore.refresh(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DS.Palette.glassFillHi))
            }
            .buttonStyle(.plain)
            .help(String(localized: "overview.refresh"))
            .rotationEffect(.degrees(usageStore.isLoading ? 360 : 0))
            .animation(usageStore.isLoading ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: usageStore.isLoading)
        }
    }

    private var accountsSummary: String {
        let count = accountsStore.rows.count
        if let lastUpdate = usageStore.lastUpdate {
            return String(format: String(localized: "overview.summary.updated"), count, lastUpdate.relativeFormatted)
        }
        return String(format: String(localized: "overview.summary"), count)
    }

    // MARK: - Rows

    private var accountRows: some View {
        VStack(spacing: DS.Spacing.sm) {
            ForEach(accountsStore.groupedRows, id: \.provider) { group in
                if group.rows.isEmpty {
                    OverviewDisconnectedRow(provider: group.provider) {
                        showConnectSheet = true
                    }
                } else {
                    ForEach(group.rows) { row in
                        OverviewAccountRow(row: row) {
                            onSelectAccount(row.meta)
                        }
                    }
                }
            }
        }
    }

    private var footerHint: some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: "info.circle")
                .font(.system(size: 10))
            Text("overview.hint")
                .font(DS.Typography.label)
        }
        .foregroundStyle(DS.Palette.textTertiary)
        .padding(.top, DS.Spacing.xs)
    }
}

// MARK: - Account row

private struct OverviewAccountRow: View {
    let row: AccountOverviewRow
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.md) {
                ProviderLogo(provider: row.meta.agentProvider, size: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.meta.displayTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(row.meta.email ?? row.meta.name)
                        .font(.system(size: 12))
                        .foregroundStyle(DS.Palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(minWidth: 140, alignment: .leading)

                Spacer(minLength: DS.Spacing.sm)

                UsageBar(
                    label: String(localized: "overview.bar.session"),
                    pct: row.sessionPct,
                    color: DS.Palette.accentStats
                )
                UsageBar(
                    label: row.meta.agentProvider == .kimi
                        ? String(localized: "metric.quota").uppercased()
                        : String(localized: "overview.bar.weekly"),
                    pct: row.weeklyPct,
                    color: DS.Palette.semanticSuccess
                )

                HealthLabel(health: row.health)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.vertical, DS.Spacing.sm + 2)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.cardLg)
                    .fill(hovering ? DS.Palette.bgOverlay : DS.Palette.bgPanel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.cardLg)
                    .stroke(hovering ? DS.Palette.glassBorderHi : DS.Palette.glassBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct UsageBar: View {
    let label: String
    let pct: Double?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(DS.Palette.textTertiary)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text("\(Int(pct ?? 0))")
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("%")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(DS.Palette.glassFillHi)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color.opacity(0.9))
                        .frame(width: geo.size.width * min(max(pct ?? 0, 0), 100) / 100)
                }
            }
            .frame(height: 5)
        }
        .frame(width: 110)
    }
}

private struct HealthLabel: View {
    let health: AccountHealth

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .shadow(color: color.opacity(0.5), radius: 3)
            Text(key)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
        }
        .frame(width: 86, alignment: .leading)
    }

    private var color: Color {
        switch health {
        case .healthy: return DS.Palette.semanticSuccess
        case .attention: return DS.Palette.semanticWarning
        case .critical: return DS.Palette.semanticError
        case .unknown: return DS.Palette.textTertiary
        }
    }

    private var key: LocalizedStringKey {
        switch health {
        case .healthy: return "overview.health.healthy"
        case .attention: return "overview.health.attention"
        case .critical: return "overview.health.critical"
        case .unknown: return "overview.health.nodata"
        }
    }
}

private struct OverviewDisconnectedRow: View {
    let provider: AgentProvider
    let action: () -> Void

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            ProviderLogo(provider: provider, size: 24)
                .saturation(0.2)
                .opacity(0.6)
            VStack(alignment: .leading, spacing: 2) {
                Text(provider.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DS.Palette.textSecondary)
                Text("sidebar.account.notconnected")
                    .font(.system(size: 12))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Spacer()
            Button(action: action) {
                Text("overview.connect")
                    .font(DS.Typography.label.weight(.semibold))
                    .foregroundStyle(DS.Palette.brandPrimary)
                    .padding(.horizontal, DS.Spacing.sm)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.small)
                            .stroke(DS.Palette.brandPrimary.opacity(0.5), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.sm + 2)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.cardLg)
                .fill(DS.Palette.bgPanel.opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.cardLg)
                .stroke(DS.Palette.glassBorder, lineWidth: 1)
        )
    }
}
