import SwiftUI

/// Per-agent detail screen (rebrand "Monitoramento" detail): auth banner
/// when needed, a session hero card, weekly (+ model-specific) cards and the
/// weekly pacing card. Reads the already-selected account from UsageStore -
/// selecting a row in the sidebar or in the Overview calls `selectAccount`
/// first, so every published field here is already scoped to this account.
struct AgentDetailView: View {
    let account: SharedProfileMeta
    @ObservedObject var accountsStore: AccountsOverviewStore
    /// Back to the Overview grid.
    let onBack: () -> Void
    /// Switch the detail to another account (sidebar/switcher sheet).
    let onSelectAccount: (SharedProfileMeta) -> Void

    @EnvironmentObject private var usageStore: UsageStore
    @EnvironmentObject private var themeStore: ThemeStore

    @State private var showSwitcher = false
    @State private var showReauthorize = false

    private var theme: ThemeColors { themeStore.current }
    private var thresholds: UsageThresholds { themeStore.thresholds }

    /// Per-account auth state: the banner only appears when THE VIEWED
    /// account actually needs a fresh sign-in. For the primary account that
    /// is the main flow's tokenUnavailable state; for every other account
    /// it is the flag ProfileUsageSyncService writes into the shared JSON
    /// when that account's credentials die. Rate-limit/network errors of
    /// OTHER accounts never leak into this screen.
    private var needsAuth: Bool {
        if account.isPrimary {
            return usageStore.errorState == .tokenUnavailable
        }
        return accountsStore.row(for: account.name)?.needsAuth == true
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                header

                if needsAuth {
                    authBanner
                }

                sessionHeroCard

                HStack(spacing: DS.Spacing.md) {
                    metricCard(
                        label: usageStore.sevenDayMetricLabel,
                        pct: usageStore.sevenDayPct,
                        resetText: weeklyResetText,
                        fillColor: DS.Palette.semanticSuccess
                    )
                    if usageStore.lastUsage?.sevenDaySonnet != nil {
                        metricCard(
                            label: String(localized: "widget.sonnet").uppercased(),
                            pct: usageStore.sonnetPct,
                            resetText: usageStore.sonnetReset,
                            fillColor: DS.Palette.accentStats
                        )
                    }
                }

                if let pacing = usageStore.pacingResult {
                    pacingCard(pacing)
                }
            }
            .padding(DS.Spacing.lg)
        }
        .scrollIndicators(.never)
        .sheet(isPresented: $showSwitcher) {
            AccountSwitcherSheet(
                accountsStore: accountsStore,
                selectedAccountName: account.name,
                onSelect: onSelectAccount
            )
        }
        .sheet(isPresented: $showReauthorize) {
            ReauthorizeSheet(account: account)
        }
    }

    // MARK: - Header (back + serif title + account chip + refresh)

    private var header: some View {
        HStack(spacing: DS.Spacing.sm) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DS.Palette.glassFillHi))
            }
            .buttonStyle(.plain)
            .help(String(localized: "overview.back"))

            Text("overview.title")
                .font(.system(size: 22, weight: .medium, design: .serif))
                .foregroundStyle(DS.Palette.textPrimary)

            Button {
                showSwitcher = true
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    ProviderLogo(provider: account.agentProvider, size: 14)
                    Text(account.pickerLabel)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                .padding(.horizontal, DS.Spacing.xs)
                .padding(.vertical, 5)
                .background(Capsule().fill(DS.Palette.bgPanel))
                .overlay(Capsule().stroke(DS.Palette.glassBorderHi, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer()

            if let lastUpdate = usageStore.lastUpdate {
                Text(String(format: String(localized: "menubar.updated"), lastUpdate.relativeFormatted))
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Button {
                Task { await usageStore.refresh(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.small)
                            .fill(DS.Palette.bgPanel)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.small)
                            .stroke(DS.Palette.glassBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help(String(localized: "overview.refresh"))
        }
    }

    // MARK: - Auth banner (rebrand style + working Reauthorize action)

    private var authBanner: some View {
        HStack(spacing: DS.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 14))
                .foregroundStyle(DS.Palette.semanticWarning)
            HStack(spacing: 4) {
                Text(String(localized: "auth.banner.title"))
                    .font(DS.Typography.body.weight(.semibold))
                    .foregroundStyle(DS.Palette.semanticWarning)
                Text(String(localized: "auth.banner.body"))
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                showReauthorize = true
            } label: {
                Text("auth.banner.action")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DS.Palette.semanticWarning)
                    .padding(.horizontal, DS.Spacing.sm)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.small)
                            .fill(DS.Palette.semanticWarning.opacity(0.10))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.small)
                            .stroke(DS.Palette.semanticWarning.opacity(0.30), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.card)
                .fill(DS.Palette.semanticWarning.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.card)
                .stroke(DS.Palette.semanticWarning.opacity(0.22), lineWidth: 1)
        )
    }

    // MARK: - Session hero

    private var sessionHeroCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.xs) {
                    Circle()
                        .fill(DS.Palette.semanticSuccess)
                        .frame(width: 6, height: 6)
                        .shadow(color: DS.Palette.semanticSuccess.opacity(0.5), radius: 3)
                    Text("detail.session.label")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.0)
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(usageStore.fiveHourPct)")
                        .font(.system(size: 56, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("%")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                HStack(spacing: DS.Spacing.xs) {
                    Image(systemName: "clock")
                        .font(.system(size: 10))
                    Text(sessionResetText)
                        .font(.system(size: 12, design: .monospaced))
                }
                .foregroundStyle(DS.Palette.textTertiary)
            }
            Spacer()
            HeroRing(percentage: usageStore.fiveHourPct, gradient: gaugeGradient(for: Double(usageStore.fiveHourPct)))
        }
        .padding(DS.Spacing.lg)
        .frame(maxWidth: .infinity, minHeight: 170)
        .background(cardBackground)
    }

    private var sessionResetText: String {
        guard usageStore.lastUsage?.fiveHour?.resetsAtDate != nil else {
            return String(localized: "detail.reset.unknown")
        }
        return String(format: String(localized: "detail.reset.in"), usageStore.fiveHourReset)
    }

    private var weeklyResetText: String {
        guard usageStore.lastUsage?.sevenDay != nil else {
            return String(localized: "detail.reset.unknown")
        }
        return String(format: String(localized: "detail.reset.in"), usageStore.sevenDayReset)
    }

    // MARK: - Weekly / model cards

    private func metricCard(label: String, pct: Int, resetText: String, fillColor: Color) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(DS.Palette.textTertiary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(pct)")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("%")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(DS.Palette.glassFillHi)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(fillColor.opacity(0.9))
                        .frame(width: geo.size.width * min(Double(pct), 100) / 100)
                }
            }
            .frame(height: 6)
            Text(resetText)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(DS.Palette.textTertiary)
        }
        .padding(DS.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    // MARK: - Pacing

    private func pacingCard(_ pacing: PacingResult) -> some View {
        let zoneColor = theme.pacingColor(for: pacing.zone)
        return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text("detail.pacing.label")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.0)
                        .foregroundStyle(DS.Palette.textTertiary)
                    HStack(spacing: DS.Spacing.xs) {
                        Circle()
                            .fill(zoneColor)
                            .frame(width: 6, height: 6)
                            .shadow(color: zoneColor.opacity(0.5), radius: 3)
                        Text(zoneLabel(pacing.zone))
                            .font(DS.Typography.title2)
                            .foregroundStyle(zoneColor)
                    }
                }
                Spacer()
                Text("\(pacing.delta >= 0 ? "+" : "")\(Int(pacing.delta))%")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(zoneColor)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    // 4-zone pace spectrum, dimmed
                    LinearGradient(
                        colors: [
                            DS.Palette.semanticSuccess.opacity(0.22),
                            DS.Palette.semanticWarning.opacity(0.18),
                            DS.Palette.semanticError.opacity(0.18),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    // Ideal-pace needle
                    Rectangle()
                        .fill(DS.Palette.textPrimary)
                        .frame(width: 3, height: 14)
                        .shadow(color: DS.Palette.textPrimary.opacity(0.5), radius: 4)
                        .position(x: geo.size.width * min(max(pacing.expectedUsage / 100, 0), 1), y: 4)
                }
            }
            .frame(height: 8)
            Text(pacing.message)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .padding(DS.Spacing.md)
        .background(cardBackground)
    }

    private func zoneLabel(_ zone: PacingZone) -> String {
        switch zone {
        case .chill: return String(localized: "pacing.zone.chill")
        case .onTrack: return String(localized: "pacing.zone.ontrack")
        case .warning: return String(localized: "pacing.zone.warning")
        case .hot: return String(localized: "pacing.zone.hot")
        }
    }

    // MARK: - Styling helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: DS.Radius.cardLg)
            .fill(DS.Palette.bgPanel)
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.cardLg)
                    .stroke(DS.Palette.glassBorder, lineWidth: 1)
            )
    }

    private func gaugeGradient(for pct: Double) -> LinearGradient {
        theme.gaugeGradient(for: pct, thresholds: thresholds)
    }
}

// MARK: - Hero ring (rebrand spec: warm track, gradient arc, % + "used" inside)

/// The session hero ring. Unlike the popover's RingGauge, the rebrand spec
/// puts the percentage and a "used" caption INSIDE the ring and skips the
/// heavy neon glow.
private struct HeroRing: View {
    let percentage: Int
    let gradient: LinearGradient

    @State private var animatedPct: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .stroke(DS.Palette.glassFillHi, lineWidth: 9)
            Circle()
                .trim(from: 0, to: animatedPct / 100)
                .stroke(gradient, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Text("\(percentage)%")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("detail.ring.used")
                    .font(.system(size: 9))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
        }
        .frame(width: 120, height: 120)
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7)) {
                animatedPct = Double(percentage)
            }
        }
        .onChange(of: percentage) { _, newValue in
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                animatedPct = Double(newValue)
            }
        }
    }
}
