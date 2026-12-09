import ActivityKit
import FlightActivityKit
import SwiftUI
import WidgetKit

/// The flight Live Activity. The views live in FlightActivityKit, shared with the snapshot tests; this
/// only places them on the lock screen and in the Dynamic Island.
struct FlightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { context in
            // `isStale`: no news since the content's stale date (20 minutes while the flight moves), so
            // the card greys and says the times may be old instead of looking live.
            FlightActivityRouteLockScreen(FlightActivityDisplay(context.attributes, context.state,
                                                                twelveHour: SharedSettings.twelveHour(), now: .now,
                                                                isStale: context.isStale))
                .activityBackgroundTint(Color(red: 0.02, green: 0.027, blue: 0.047))
                .activitySystemActionForegroundColor(ActivityPalette.primary)
                // A tap on the lock screen opens this flight, not just the app.
                .widgetURL(FlightLink.url(for: context.attributes.flightId))
        } dynamicIsland: { context in
            let display = FlightActivityDisplay(context.attributes, context.state, twelveHour: SharedSettings.twelveHour(), now: .now,
                                                isStale: context.isStale)
            return DynamicIsland {
                // The whole expanded island is one view in the bottom region, with no margins, so the
                // map and the edge progress fill it (FL-29).
                DynamicIslandExpandedRegion(.bottom) {
                    FlightActivityRouteExpanded(display)
                }
            } compactLeading: {
                FlightActivityRouteCompactLeading(display)
            } compactTrailing: {
                FlightActivityRouteCompactTrailing(display)
            } minimal: {
                FlightActivityRouteMinimal(display)
            }
            .contentMargins(.all, 0, for: .expanded)
            // A tap on the island (compact, minimal or expanded) opens this flight too.
            .widgetURL(FlightLink.url(for: context.attributes.flightId))
            .keylineTint(ActivityPalette.color(display.level))
        }
    }
}
