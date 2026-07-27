import SwiftUI

/// Account switcher sheet (rebrand popover): search field, accounts grouped
/// by vendor with a mini weekly-usage bar, checkmark on the active account,
/// and a footer with Add account / Manage. Opened from the account chip in
/// the agent detail header.
struct AccountSwitcherSheet: View {
    @ObservedObject var accountsStore: AccountsOverviewStore
    /// Currently selected account name (gets the checkmark).
    let selectedAccountName: String?
    let onSelect: (SharedProfileMeta) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var showConnect = false

    private var filteredGroups: [(provider: AgentProvider, rows: [AccountOverviewRow])] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return accountsStore.groupedRows.compactMap { group in
            guard !q.isEmpty else { return group }
            let rows = group.rows.filter {
                $0.meta.pickerLabel.lowercased().contains(q)
                    || ($0.meta.email?.lowercased().contains(q) ?? false)
                    || group.provider.displayName.lowercased().contains(q)
                    || group.provider.vendorName.lowercased().contains(q)
            }
            // A provider-name match keeps its rows even when empty (the
            // disconnected row below acts as the connect affordance).
            let providerMatches = group.provider.displayName.lowercased().contains(q)
                || group.provider.vendorName.lowercased().contains(q)
            return (rows.isEmpty && !providerMatches) ? nil : (group.provider, rows)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Search
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(DS.Palette.textTertiary)
                TextField(String(localized: "switcher.search"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(DS.Palette.textPrimary)
            }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.vertical, DS.Spacing.sm)

            Rectangle().fill(DS.Palette.glassBorder).frame(height: 1)

            // Rows
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if filteredGroups.isEmpty {
                        Text("switcher.empty")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, DS.Spacing.lg)
                    }
                    ForEach(filteredGroups, id: \.provider) { group in
                        Text(group.provider.vendorName.uppercased())
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(1.0)
                            .foregroundStyle(DS.Palette.textTertiary)
                            .padding(.horizontal, DS.Spacing.sm)
                            .padding(.top, DS.Spacing.xs)

                        if group.rows.isEmpty {
                            SwitcherDisconnectedRow(provider: group.provider) {
                                showConnect = true
                            }
                        } else {
                            ForEach(group.rows) { row in
                                SwitcherRow(
                                    row: row,
                                    isSelected: row.meta.name == selectedAccountName
                                ) {
                                    onSelect(row.meta)
                                    dismiss()
                                }
                            }
                        }
                    }
                }
                .padding(DS.Spacing.xs)
            }
            .scrollIndicators(.never)
            .frame(maxHeight: 380)

            Rectangle().fill(DS.Palette.glassBorder).frame(height: 1)

            // Footer
            HStack {
                Button {
                    showConnect = true
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        Text("switcher.add")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(DS.Palette.accentStats)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    dismiss()
                    NotificationCenter.default.post(
                        name: .navigateToSection,
                        object: nil,
                        userInfo: ["section": "settings"]
                    )
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11))
                        Text("switcher.manage")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(DS.Palette.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.vertical, DS.Spacing.sm)
        }
        .frame(width: 400)
        .background(DS.Palette.bgPanel)
        .sheet(isPresented: $showConnect) {
            ConnectAccountSheet()
        }
    }
}

private struct SwitcherRow: View {
    let row: AccountOverviewRow
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.sm) {
                ProviderLogo(provider: row.meta.agentProvider, size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.meta.displayTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(row.meta.email ?? row.meta.name)
                        .font(.system(size: 11.5))
                        .foregroundStyle(DS.Palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if let weekly = row.weeklyPct {
                    VStack(alignment: .trailing, spacing: 4) {
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(DS.Palette.glassFillHi)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(DS.Palette.accent(for: row.meta.agentProvider).opacity(0.9))
                                .frame(width: 52 * min(max(weekly, 0), 100) / 100)
                        }
                        .frame(width: 52, height: 4)
                        Text("\(Int(weekly))%")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(DS.Palette.textTertiary)
                    }
                }
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DS.Palette.accentStats)
                }
            }
            .padding(.horizontal, DS.Spacing.sm)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.small)
                    .fill(isSelected
                          ? DS.Palette.accentStats.opacity(0.10)
                          : (hovering ? DS.Palette.glassFill : .clear))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct SwitcherDisconnectedRow: View {
    let provider: AgentProvider
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.sm) {
                ProviderLogo(provider: provider, size: 18)
                    .saturation(0.2)
                    .opacity(0.6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(DS.Palette.textSecondary)
                    Text("sidebar.account.notconnected")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(.horizontal, DS.Spacing.sm)
            .padding(.vertical, 9)
        }
        .buttonStyle(.plain)
    }
}
