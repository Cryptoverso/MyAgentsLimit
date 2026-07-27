import AppIntents
import Foundation
import WidgetKit
import os.log

private let queryLogger = Logger(subsystem: "com.cryptoverso.myagentslimit.widget", category: "ProfileQuery")

/// Widget configuration: right-click a desktop widget > Edit Widget > Account.
/// Two widgets side by side can therefore watch two different Claude accounts
/// (e.g. two clausona profiles).
///
/// The account is stored as a plain profile-name String, NOT an AppEntity.
/// On macOS the entity round-trip is broken for widget configuration: the
/// Edit Widget sheet saves the chosen entity, but at timeline time the stored
/// value is never re-resolved through the entity's EntityQuery
/// (`entities(for:)` is never invoked), so `configuration.profile` always
/// arrived nil/default and every widget stayed pinned to the primary account.
/// A String decodes straight out of the stored configuration with no
/// resolution step, so the selection always reaches the provider.
///
/// Fallback semantics: nil or any stored name that is not in the clausona
/// registry (renamed profile, the localized "Active account" option, another
/// language's label) = follow the active/default account - which is also the
/// exact single-account behaviour when clausona isn't installed.
struct SelectProfileIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Account"
    static let description = IntentDescription("Choose which Claude account this widget shows.")

    @Parameter(title: "Account", optionsProvider: ProfileOptionsProvider())
    var profileName: String?

    init() {}

    init(profileName: String?) {
        self.profileName = profileName
    }

    /// The "follow the default account" choice, listed first in the picker.
    /// Localized display text doubles as the stored value; since it can never
    /// collide with a real clausona profile lookup it falls through to the
    /// active-account path in the provider.
    static var activeAccountOption: String {
        String(localized: "widget.profile.active")
    }

    struct ProfileOptionsProvider: DynamicOptionsProvider {
        func results() async throws -> [String] {
            let shared = SharedFileService()
            shared.invalidateCache()
            // Options are the picker labels ("Claude - a@b.c", "Kimi", …) so
            // the Edit Widget sheet reads like the dashboard switcher. The
            // provider resolves a stored label back to the account's storage
            // key (and still accepts bare legacy keys stored by older builds).
            let labels = shared.knownProfiles.map(\.pickerLabel)
            queryLogger.info("options requested, accounts=\(labels, privacy: .public)")
            return [SelectProfileIntent.activeAccountOption] + labels
        }

        func defaultResult() async -> String? {
            SelectProfileIntent.activeAccountOption
        }
    }
}
