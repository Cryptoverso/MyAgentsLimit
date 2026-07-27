import WidgetKit
import SwiftUI

// Every widget uses AppIntentConfiguration + SelectProfileIntent: right-click
// a widget on the desktop > Edit Widget > Account, and it pins to a specific
// clausona profile. The default ("Active account") mirrors the original
// single-account behaviour, so setups without clausona work unchanged.

struct MyAgentsLimitWidget: Widget {
    let kind: String = "MyAgentsLimitWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectProfileIntent.self, provider: ProfileProvider()) { entry in
            UsageWidgetView(entry: entry)
        }
        .configurationDisplayName("MyAgentsLimit")
        .description(String(localized: "widget.description.usage"))
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct PacingWidget: Widget {
    let kind: String = "PacingWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectProfileIntent.self, provider: ProfileProvider()) { entry in
            PacingGlanceWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "widget.title.pacingGlance"))
        .description(String(localized: "widget.description.pacing"))
        .supportedFamilies([.systemSmall])
    }
}

/// Small widget : single big ring gauge for the 5h session, Smart Color v2 driven.
struct SessionRingWidget: Widget {
    let kind: String = "SessionRingWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectProfileIntent.self, provider: ProfileProvider()) { entry in
            SessionRingWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "widget.title.sessionRing"))
        .description(String(localized: "widget.description.sessionRing"))
        .supportedFamilies([.systemSmall])
    }
}

/// Medium widget : signature pacing graph (equilibrium diagonal + actual trajectory).
struct PacingGraphWidget: Widget {
    let kind: String = "PacingGraphWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectProfileIntent.self, provider: ProfileProvider()) { entry in
            PacingGraphWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "widget.title.pacingGraph"))
        .description(String(localized: "widget.description.pacingGraph"))
        .supportedFamilies([.systemMedium])
    }
}

/// Small + medium widget : the paid Extra Credits pool on its own, for
/// accounts whose primary signal is overage spend (e.g. Enterprise).
struct ExtraCreditsWidget: Widget {
    let kind: String = "ExtraCreditsWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectProfileIntent.self, provider: ProfileProvider()) { entry in
            ExtraCreditsWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "widget.title.extraCredits"))
        .description(String(localized: "widget.description.extraCredits"))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Large widget : last 7 days tokens-over-time bar chart with delta vs yesterday.
/// Note: the token history comes from local JSONL session parsing and is not
/// split per account - this widget always shows the machine-wide history.
struct HistorySparklineWidget: Widget {
    let kind: String = "HistorySparklineWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectProfileIntent.self, provider: ProfileProvider()) { entry in
            HistorySparklineWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "widget.title.historySparkline"))
        .description(String(localized: "widget.description.historySparkline"))
        .supportedFamilies([.systemLarge])
    }
}

@main
struct MyAgentsLimitWidgetBundle: WidgetBundle {
    var body: some Widget {
        MyAgentsLimitWidget()
        PacingWidget()
        SessionRingWidget()
        PacingGraphWidget()
        HistorySparklineWidget()
        ExtraCreditsWidget()
    }
}
