import SwiftUI

// MARK: - Wording

/// The words of the flight sheet's hero status card (R3). No SwiftUI here, so the tests read the exact text.
///
/// One card says it all in as few words as it can: the headline, the time left, the line the outlook rests on
/// (or the canceled or diverted sentence), and the progress along the route. Its colour is the level of
/// `FlightStatusSummary`, so the hero and the home row always agree, except under a predicted delay: the
/// airline still says "On time", so the hero is amber (plain when the confidence is low), never green.
struct HeroFacts: Equatable, Sendable {
    /// "11m late", "Canceled", "Diverted to OAK".
    var headline: String
    /// "Arrives in 6h 49m · Airline estimate".
    var subline: String?
    /// What the headline rests on ("Predicted. ..."), or the canceled or diverted sentence.
    var note: String?
    /// The delay level behind the bar, the headline and the progress colour.
    var level: DelayLevel
    /// Fraction of the trip flown, 0...1; nil hides the progress bar (canceled, diverted).
    var progress: Double?
    /// The gate grid shows for every flight but a canceled or diverted one (`GlanceFacts.isShown`).
    var showsGrid: Bool

    /// The headline names a delay of 1 to 14 min (`FlightStatusSummary.isSlightlyLate`).
    var isSlightlyLate = false

    /// The confidence of the predicted delay the headline names; nil when the headline is the airline's.
    var predicted: DelayPrediction.Confidence?

    /// The bar and progress colour (the delay colour, red for canceled, plain for a slight delay).
    var tone: Color {
        if let predicted { return predicted == .low ? Theme.primary : Theme.late }
        return isSlightlyLate ? Theme.primary : FlightStatusSummary.tone(for: level)
    }
    /// The headline's colour.
    var textTone: Color {
        if let predicted { return predicted == .low ? Theme.primary : Theme.lateText }
        return isSlightlyLate ? Theme.primary : FlightStatusSummary.textTone(for: level)
    }

    static let canceledNote = "The airline canceled this flight. Check with them for a new booking."

    /// - Parameters:
    ///   - planned: the planned destination (nil once diverted elsewhere), for the distance once down.
    ///   - actual: where the flight actually goes (the diversion target when diverted).
    static func make(_ f: Flight, airline: Airline?, origin: Airport?, planned: Airport?, actual: Airport?,
                     prediction: DelayPrediction?, unit: DistanceUnit, clock: TimeStyle, now: Date) -> HeroFacts {
        let summary = FlightStatusSummary.make(for: f, now: now, origin: origin, destination: actual, clock: clock)
        let outlook = GlanceFacts.outlook(f, prediction: prediction)
        let countdown = DetailFacts.countdown(f, destination: actual, now: now)

        let headline: String, note: String?
        switch f.status {
        case .canceled:
            headline = Format.words("Canceled"); note = UIText.localized(canceledNote)
        case .departed, .enRoute:
            headline = summary.text; note = nil
        case .landed, .arrived:
            headline = summary.text; note = nil
        case .diverted:
            headline = summary.text
            let to = actual.flatMap { $0.id == f.destinationIcao ? nil : "\($0.city) (\($0.iata ?? $0.id))" }
            let planned = f.destinationCode
            note = to.map { Format.words("Landing at \($0) instead of \(planned).") }
                ?? Format.words("Not landing at \(planned). The new airport is not known yet.")
        default:
            headline = outlook?.title ?? countdown; note = outlook?.text
        }

        // The time left and what it rests on, or how long the trip took.
        let subline: String? = switch f.status {
        case .canceled, .diverted: nil
        case .landed, .arrived: DetailFacts.landedCaption(f, origin: origin, destination: planned, unit: unit)
        case .departed, .enRoute:
            f.estimatedIn == nil ? nil : [countdown, Format.words("Airline estimate")].joined(separator: " · ")
        case .scheduled, .unknown: countdown == Format.words("Scheduled") || countdown == headline ? nil : countdown
        }

        let progress: Double? = switch f.status {
        case .canceled, .diverted: nil
        case .landed, .arrived: 1
        case .departed, .enRoute: summary.progress ?? f.progress(at: now)
        case .scheduled, .unknown: 0
        }
        let waiting = f.status == .scheduled || f.status == .unknown
        let predicted = waiting && outlook?.isPrediction == true ? prediction?.confidence : nil
        return HeroFacts(headline: headline, subline: subline,
                         note: note, level: summary.level, progress: progress, showsGrid: GlanceFacts.isShown(f),
                         isSlightlyLate: summary.isSlightlyLate, predicted: predicted)
    }

}

// MARK: - Card

/// The flight sheet's hero (R3): one white card with a 4 pt delay-colour bar on its leading edge. The headline
/// in the delay colour, the subline, the line it rests on, a progress bar with the two airport codes at its
/// ends, then the two facts that still matter (`GlanceFacts.cells`).
/// Penpot: Card/Status
struct DetailHeroCard: View {
    var facts: HeroFacts
    var flight: Flight
    var origin: Airport?
    var aircraft: AircraftType?
    var pass: BoardingPass?
    var predictedGate: GatePrediction?
    /// When the flight was fetched and how long it stays fresh: "Last update 12 min. ago" beside the headline
    /// once older than the TTL (E9); nil hides it (a Passport flight, or the refresh error card says it).
    var freshness: (fetchedAt: Date, ttl: Duration)? = nil
    var now: Date
    var onAirport: (String) -> Void
    @Environment(\.units) private var units
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        RefinedCard(severity: facts.tone, padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                headline
                if let progress = facts.progress {
                    route(progress)
                }
                if facts.showsGrid {
                    Hairline().scaledPadding(.bottom, 14)
                    grid
                }
            }
        }
        .id("glance")
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ui: facts.headline)
                    .scaledFont(19, weight: .semibold)
                    // The words take the text tone (A3); the bar and the progress keep `tone`.
                    .foregroundStyle(facts.textTone)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if let freshness {
                StaleBadge(fetchedAt: freshness.fetchedAt, ttl: freshness.ttl, now: now, style: .badge,
                           hidesWhileFresh: true)
            }
            if let subline = facts.subline {
                Text(ui: subline)
                    .themeFont(.sectionSubtitle)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = facts.note {
                Text(ui: note)
                    .themeFont(.sectionSubtitle)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func route(_ progress: Double) -> some View {
        HStack(spacing: 12) {
            airportLink(arriving: false)
            FlightProgressBar(progress: progress, tone: facts.tone, showsHead: flight.status == .departed
                              || flight.status == .enRoute)
            airportLink(arriving: true)
        }
    }

    private func airportLink(arriving: Bool) -> some View {
        let code = arriving ? flight.destinationCode : flight.originCode
        return Button {
            onAirport(arriving ? flight.destinationIcao : flight.originIcao)
        } label: {
            Text(verbatim: code)
                .scaledFont(13, weight: .bold)
                .foregroundStyle(Theme.primary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(arriving ? "Arrival airport" : "Departure airport")
        .accessibilityValue(Text(verbatim: code))
        .accessibilityIdentifier(arriving ? "flight.route.arrival" : "flight.route.departure")
    }

    @ViewBuilder private var grid: some View {
        let cells = GlanceFacts.cells(flight, pass: pass, aircraft: aircraft, predictedGate: predictedGate,
                                      tz: origin?.timeZone ?? .gmt, clock: units.clock, now: now)
        // The gate the traveller walks to next wears the yellow of the airport's signs.
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(cells.enumerated()), id: \.offset) { i, c in cell(c, badge: i == 0) }
            }
        } else {
            HStack(alignment: .top, spacing: 16) {
                ForEach(Array(cells.enumerated()), id: \.offset) { i, c in cell(c, badge: i == 0) }
            }
        }
    }

    /// One grid cell: the small caps label, the value (a yellow badge for the posted gate),
    /// and its caption ("Terminal 2E", "Left at 03:12", "Predicted" in amber).
    private func cell(_ c: GlanceFacts.Cell, badge: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: UIText.localized(c.label).uppercased())
                .scaledFont(12, weight: .medium)
                .foregroundStyle(Theme.secondary)
            if badge && c.kind == .known {
                Text(ui: c.value)
                    .scaledFont(18, weight: .bold)
                    .monospacedDigit()
                    .foregroundStyle(Theme.gateInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .scaledPadding(.horizontal, 8)
                    .scaledPadding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.gateBadge))
            } else {
                Text(ui: c.value)
                    .scaledFont(20, weight: c.kind == .placeholder ? .medium : .bold)
                    .monospacedDigit()
                    .foregroundStyle(c.kind == .placeholder ? Theme.secondary : Theme.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let caption = c.caption {
                Text(ui: caption)
                    .scaledFont(13, weight: c.kind == .known ? .regular : .medium)
                    .foregroundStyle(c.kind == .predicted || c.kind == .estimated ? Theme.lateText : Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
