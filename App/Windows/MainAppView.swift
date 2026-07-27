import SwiftUI

/// Main window root (rebrand): custom titlebar on top, primary sidebar on
/// the left (spaces nav + account list) and the active space on the right.
/// Spaces: Overview (all accounts), History, Settings. Selecting an account
/// in the sidebar or in the Overview opens the per-agent detail screen
/// inside the Overview space.
struct MainAppView: View {
    @EnvironmentObject private var usageStore: UsageStore
    @EnvironmentObject private var themeStore: ThemeStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var updateStore: UpdateStore
    @EnvironmentObject private var sessionStore: SessionStore

    @State private var selectedSpace: AppSpace = .monitoring
    @State private var selectedSettingsSection: SettingsSection = .general
    /// Account shown in the detail screen; nil = the Overview grid.
    @State private var detailAccount: SharedProfileMeta?
    @State private var powerHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Blur burst transition between spaces. `displayedSpace` lags
    // `selectedSpace` until the blur peak, where the content swap fires
    // inside `withTransaction(animation: nil)` so the swap is invisible
    // under the full blur (no implicit crossfade).
    @State private var displayedSpace: AppSpace = .monitoring
    @State private var transitionBlur: CGFloat = 0
    @State private var isTransitioningSpace = false

    // Hoisted from the child views so each store's cache outlives the
    // navigation-driven view destruction; re-entering a space hits warm
    // data instead of triggering a fresh load. `insightsStore` no longer has
    // a window UI consumer, but stays alive because it computes the
    // `lastWeekDailyTotals` the History Sparkline WIDGET renders.
    @StateObject private var historyStore = HistoryStore()
    @StateObject private var accountsStore = AccountsOverviewStore()
    @StateObject private var insightsStore = MonitoringInsightsStore()

    var body: some View {
        Group {
            if settingsStore.hasCompletedOnboarding {
                mainContent
            } else {
                onboardingContent
            }
        }
        .environment(\.glowIntensity, settingsStore.glowIntensity)
    }

    // MARK: - Main

    private var mainContent: some View {
        VStack(spacing: 0) {
            titleBar

            Rectangle()
                .fill(DS.Palette.glassBorder)
                .frame(height: 1)

            HStack(spacing: 0) {
                AppSidebar(
                    selectedSpace: $selectedSpace,
                    selectedSettingsSection: $selectedSettingsSection,
                    detailAccount: $detailAccount,
                    accountsStore: accountsStore
                )
                .frame(width: 262)

                Group {
                    switch displayedSpace {
                    case .monitoring:
                        if let account = detailAccount {
                            AgentDetailView(account: account, accountsStore: accountsStore, onBack: {
                                detailAccount = nil
                            }, onSelectAccount: { meta in
                                usageStore.selectAccount(meta)
                                detailAccount = meta
                            })
                        } else {
                            OverviewView(accountsStore: accountsStore) { meta in
                                usageStore.selectAccount(meta)
                                detailAccount = meta
                            }
                        }
                    case .history:
                        HistoryView(store: historyStore)
                    case .settings:
                        SettingsRootView(selection: $selectedSettingsSection)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(displayedSpace)
                .blur(radius: reduceMotion ? 0 : transitionBlur)
                .opacity(reduceMotion ? max(0, 1 - transitionBlur) : 1)
                // Safety net: ensure no implicit animation runs on the
                // `displayedSpace` swap (the flip is also wrapped in
                // `withTransaction(animation: nil)` upstream).
                .animation(nil, value: displayedSpace)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .dsWindowBackground()
        .overlay {
            if updateStore.updateState.isModalVisible {
                UpdateModalView()
                    .transition(.opacity)
                    .animation(DS.Motion.springSoft, value: updateStore.updateState.isModalVisible)
            }
        }
        .onAppear {
            accountsStore.reload()
            insightsStore.warmIfStale()
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
            accountsStore.reload()
        }
        .onChange(of: usageStore.lastUpdate) { _, _ in
            accountsStore.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: .navigateToSection)) { notification in
            guard let payload = notification.userInfo?["section"] as? String,
                  let target = NavigationTarget.parse(payload) else { return }
            // No `withAnimation` wrap - the blur burst is driven by
            // `onChange(of: selectedSpace)` with its own contexts.
            detailAccount = nil
            selectedSpace = target.space
            if let sub = target.settingsSection {
                withAnimation(DS.Motion.springSnap) {
                    selectedSettingsSection = sub
                }
            }
        }
        .onChange(of: selectedSpace) { _, newSpace in
            performSpaceTransition(to: newSpace)
        }
    }

    // MARK: - Custom titlebar

    /// Centered logo + product name; power button on the right. The real
    /// traffic lights overlay the left edge (window is fullSizeContentView
    /// with a hidden title), so this row is purely decorative + actions.
    private var titleBar: some View {
        ZStack {
            HStack(spacing: 6) {
                Image("Logo")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 12, height: 12)
                Text("MyAgentsLimit")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DS.Palette.textSecondary)
            }

            HStack {
                Spacer()
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(powerHovering ? DS.Palette.semanticError : DS.Palette.textTertiary)
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(powerHovering
                                      ? DS.Palette.semanticError.opacity(0.18)
                                      : DS.Palette.glassFill)
                                .overlay(
                                    Circle().stroke(
                                        powerHovering
                                            ? DS.Palette.semanticError.opacity(0.55)
                                            : DS.Palette.glassBorderLo,
                                        lineWidth: 1
                                    )
                                )
                        )
                        .shadow(color: powerHovering ? DS.Palette.semanticError.opacity(0.55) : .clear,
                                radius: powerHovering ? 8 : 0)
                        .scaleEffect(powerHovering && !reduceMotion ? 1.05 : 1.0)
                }
                .buttonStyle(.plain)
                .help(String(localized: "menubar.quit"))
                .padding(.trailing, DS.Spacing.sm)
                .onHover { hovering in
                    withAnimation(DS.Motion.springSnap) { powerHovering = hovering }
                }
            }
        }
        .frame(height: 34)
    }

    // MARK: - Blur burst transition between spaces

    /// Drives the inter-space transition: easeIn ramp-up to peak blur,
    /// instant content swap (no implicit animation) while fully blurred,
    /// then easeOut ramp-down. Reduce-motion bypasses blur and fades the
    /// surface via opacity derived from the same `transitionBlur` ramp.
    private func performSpaceTransition(to newSpace: AppSpace) {
        guard newSpace != displayedSpace else { return }

        // A transition is already in flight. Don't start a second one - it
        // reconciles against the latest `selectedSpace` when it finishes
        // (see the swap and the tail re-check below), so rapid clicks never
        // leave the nav and the content showing different spaces.
        if isTransitioningSpace { return }
        isTransitioningSpace = true

        let rampUp: Double = reduceMotion ? 0.09 : 0.16
        let rampDown: Double = reduceMotion ? 0.09 : 0.24
        let blurPeak: CGFloat = 5

        withAnimation(.easeIn(duration: rampUp)) {
            transitionBlur = blurPeak
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + rampUp) {
            // Swap to the *current* selection, not the value captured when
            // this run started - the user may have clicked again during the
            // ramp-up, and the nav already reflects that newer choice.
            let target = self.selectedSpace
            withTransaction(Transaction(animation: nil)) {
                self.displayedSpace = target
            }

            withAnimation(.easeOut(duration: rampDown)) {
                self.transitionBlur = 0
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + rampDown) {
                self.isTransitioningSpace = false
                // If the selection moved on again after our swap, run once
                // more to catch up so content and selector stay in sync.
                if self.selectedSpace != self.displayedSpace {
                    self.performSpaceTransition(to: self.selectedSpace)
                }
            }
        }
    }

    // MARK: - Onboarding

    private var onboardingContent: some View {
        OnboardingView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DS.Palette.bgElevated)
    }
}
