import ActivityKit
import FlightActivityKit
import SwiftUI
import WidgetKit

/// The flight Live Activity. The views live in FlightActivityKit, shared with the snapshot tests; this
/// only places them on the lock screen and in the Dynamic Island: Lock Screen A "Night map" and Island A
/// "Arc" (FL-32). The FL-29 route views stay in the package until their snapshot tests move.
struct FlightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { context in
            // `isStale`: no news since the content's stale date (20 minutes while the flight moves), so
            // the card greys and says the times may be old instead of looking live.
            FlightActivityNightMapCard(FlightActivityDisplay(context.attributes, context.state,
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
                // The two times either side of the camera, the arc, countdown and gate under it.
                DynamicIslandExpandedRegion(.leading) {
                    FlightActivityArcEnd(display, departure: true).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FlightActivityArcEnd(display, departure: false).padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    FlightActivityArcBottom(display).padding(.horizontal, 6)
                }
            } compactLeading: {
                FlightActivityArcCompactLeading(display)
            } compactTrailing: {
                FlightActivityArcCompactTrailing(display)
            } minimal: {
                FlightActivityArcMinimal(display)
            }
            // A tap on the island (compact, minimal or expanded) opens this flight too.
            .widgetURL(FlightLink.url(for: context.attributes.flightId))
            .keylineTint(display.phase == .landed ? ActivityPalette.onTime : ActivityPalette.color(display.level))
        }
    }
}

// MARK: - Previews

private extension FlightActivityAttributes {
    static let preview = FlightActivityAttributes(
        flightId: UUID(), ident: "AF84", originIata: "CDG", destinationIata: "SFO",
        scheduledOut: .now.addingTimeInterval(160 * 60), scheduledIn: .now.addingTimeInterval(830 * 60),
        originTimeZone: "Europe/Paris", destinationTimeZone: "America/Los_Angeles")
}

private extension FlightActivityAttributes.ContentState {
    static let gate = Self(status: .scheduled, gateOrigin: "K40", estimatedOut: .now.addingTimeInterval(160 * 60),
                           estimatedIn: .now.addingTimeInterval(830 * 60), boardingAt: .now.addingTimeInterval(120 * 60))
    static let gateChange = Self(status: .scheduled, gateOrigin: "K36", estimatedOut: .now.addingTimeInterval(160 * 60),
                                 estimatedIn: .now.addingTimeInterval(830 * 60), boardingAt: .now.addingTimeInterval(120 * 60),
                                 gateChangedFrom: "K40")
    static let boarding = Self(status: .scheduled, gateOrigin: "K36", estimatedOut: .now.addingTimeInterval(35 * 60),
                               estimatedIn: .now.addingTimeInterval(705 * 60), boardingAt: .now.addingTimeInterval(-5 * 60))
    static let air = Self(status: .enRoute, gateOrigin: "K36", gateDestination: "G91",
                          estimatedOut: .now.addingTimeInterval(-250 * 60), estimatedIn: .now.addingTimeInterval(420 * 60),
                          progress: 0.37, phaseStartedAt: .now.addingTimeInterval(-238 * 60))
    static let landed = Self(status: .landed, gateOrigin: "K36", gateDestination: "G91",
                             estimatedOut: .now.addingTimeInterval(-680 * 60), estimatedIn: .now.addingTimeInterval(-5 * 60),
                             progress: 1, belt: "12", phaseStartedAt: .now.addingTimeInterval(-9 * 60))
}

#Preview("Lock Screen", as: .content, using: FlightActivityAttributes.preview) {
    FlightLiveActivity()
} contentStates: {
    FlightActivityAttributes.ContentState.gate
    FlightActivityAttributes.ContentState.gateChange
    FlightActivityAttributes.ContentState.boarding
    FlightActivityAttributes.ContentState.air
    FlightActivityAttributes.ContentState.landed
}

#Preview("Island compact", as: .dynamicIsland(.compact), using: FlightActivityAttributes.preview) {
    FlightLiveActivity()
} contentStates: {
    FlightActivityAttributes.ContentState.gate
    FlightActivityAttributes.ContentState.gateChange
    FlightActivityAttributes.ContentState.air
    FlightActivityAttributes.ContentState.landed
}

#Preview("Island minimal", as: .dynamicIsland(.minimal), using: FlightActivityAttributes.preview) {
    FlightLiveActivity()
} contentStates: {
    FlightActivityAttributes.ContentState.gate
    FlightActivityAttributes.ContentState.air
    FlightActivityAttributes.ContentState.landed
}

#Preview("Island expanded", as: .dynamicIsland(.expanded), using: FlightActivityAttributes.preview) {
    FlightLiveActivity()
} contentStates: {
    FlightActivityAttributes.ContentState.gate
    FlightActivityAttributes.ContentState.gateChange
    FlightActivityAttributes.ContentState.boarding
    FlightActivityAttributes.ContentState.air
    FlightActivityAttributes.ContentState.landed
}
