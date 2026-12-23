import SwiftUI

/// The credit Avinor's terms ask for next to its data: these words, in English in every language, linked
/// to its site (partner.avinor.no/en/services/flight-data, read 2026-12-22). Lives here because the app,
/// the widgets and the watch all show it.
public enum AvinorNotice {
    public static let text = "Flight data from Avinor"
    public static let url = URL(string: "https://www.avinor.no")!
}

public extension FlightWidgetDisplay {
    /// True when Avinor feeds this flight: the view then shows `AvinorNotice.text`.
    var creditsAvinor: Bool { flight.avinor == true }

    /// What VoiceOver reads for a view that shows the credit inside one element.
    var spokenSummaryWithCredit: String {
        creditsAvinor ? "\(spokenSummary), \(AvinorNotice.text)" : spokenSummary
    }
}

/// The credit in a home screen widget. A widget's link opens the app, which opens Avinor's site
/// (`FlightLink.avinorURL`).
struct WidgetAvinorCredit: View {
    /// False draws the words alone: a small widget has a single tap target, and `ImageRenderer` (the
    /// snapshot tests) cannot draw a `Link`.
    var linked: Bool

    var body: some View {
        if linked {
            Link(destination: FlightLink.avinorURL) { words }
        } else {
            words
        }
    }

    private var words: some View {
        Text(verbatim: AvinorNotice.text)
            .activityFont(11, .medium, relativeTo: .caption2)
            .foregroundStyle(ActivityPalette.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}
