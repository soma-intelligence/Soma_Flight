import SwiftUI
import FlightCore

/// One line under a Passport card's headline figures: "Top airport", "CDG, 31 visits".
struct CardFact: Identifiable, Equatable {
    /// Steady across years, so a line's figure rolls instead of the line being replaced.
    var id: String
    /// The catalog's English key; the view localizes it.
    var label: String
    /// Ready to show, in the app's language.
    var value: String
}

/// The lines of the Passport's three cards, over figures the store holds. A line whose figure is not known
/// is left out, never shown as 0, and "most flown" lines need two flights: one is no habit.
enum PassportCardFacts {
    /// A count that makes a favourite.
    private static let habit = 2

    // MARK: Passport

    static func passport(_ d: PassportDetail, privateFlights: PrivateFlights, units: DistanceUnit,
                         airport: (String) -> Airport?, airline: (String) -> Airline?) -> [CardFact] {
        var out: [CardFact] = []
        if !d.countries.isEmpty {
            out.append(CardFact(id: "countries", label: "Countries", value: PassportFacts.count(d.countries.count)))
        }
        if d.domestic + d.international > 0 {
            out.append(CardFact(id: "scope", label: "Domestic / International",
                                value: "\(PassportFacts.count(d.domestic)) / \(PassportFacts.count(d.international))"))
        }
        if d.flights >= habit, let f = d.longestByDistance, f.distanceKm > 0 {
            let route = route(f.originIcao, f.destinationIcao, airport: airport)
            out.append(CardFact(id: "longest", label: "Longest flight",
                                value: "\(route), \(TravelFacts.distance(Int(f.distanceKm), units))"))
        }
        if let t = d.routesByFlights.first, t.flights >= habit {
            let ends = t.key.split(separator: "-").map(String.init)
            let name = ends.count == 2 ? route(ends[0], ends[1], airport: airport) : t.key
            out.append(CardFact(id: "route", label: "Top route", value: "\(name), \(flights(t.flights))"))
        }
        if let a = d.airports.first, a.visits >= habit {
            let visits = Format.words("\(Int(a.visits)) visits")
            out.append(CardFact(id: "airport", label: "Top airport",
                                value: "\(PassportLists.code(a.icao, lookup: airport)), \(visits)"))
        }
        if let t = d.airlinesByFlights.first, t.flights >= habit {
            out.append(CardFact(id: "airline", label: "Top airline",
                                value: "\(airline(t.key)?.name ?? t.key), \(flights(t.flights))"))
        }
        if privateFlights.count > 0 {
            let count = PassportFacts.count(privateFlights.count)
            out.append(CardFact(id: "private", label: "Private flights", value: privateFlights.minutes > 0
                ? "\(count), \(Format.minutes(privateFlights.minutes))" : count))
        }
        return out
    }

    // MARK: Delays

    /// On time is the report's own view: early, or up to 14 minutes late, over the flights with a known
    /// arrival. The card's headline counts every minute.
    static func delays(_ r: DelayReport, airline: (String) -> Airline?) -> [CardFact] {
        var out: [CardFact] = []
        if r.withTimes > 0 {
            let onTime = DelayReport.Share(late: r.count(.early) + r.count(.onTime), of: r.withTimes)
            out.append(CardFact(id: "onTime", label: "On time", value: "\(onTime.percent)%"))
        }
        if let worst = r.worst {
            // An import can keep an airline without its flight number.
            let ident = if worst.flight.ident.isEmpty, let key = worst.flight.airline, !key.isEmpty {
                airline(key)?.name ?? key
            } else {
                UIText.localized(Format.ident(worst.flight))
            }
            out.append(CardFact(id: "worst", label: "Worst delay", value: "\(ident), \(Format.minutes(worst.minutes))"))
        }
        // A private flight's loss has no airline to name.
        if let loss = r.airlineLosses.first(where: { !$0.key.isEmpty }) {
            out.append(CardFact(id: "airline", label: "Most time lost",
                                value: "\(airline(loss.key)?.name ?? loss.key), \(Format.minutes(loss.minutes))"))
        }
        if r.netMinutes != 0 {
            let span = Format.minutes(abs(r.netMinutes))
            out.append(CardFact(id: "net", label: "Net arrival time",
                                value: r.netMinutes > 0 ? Format.words("\(span) late") : Format.words("\(span) early")))
        }
        if r.canceled > 0 {
            out.append(CardFact(id: "canceled", label: "Canceled flights", value: PassportFacts.count(r.canceled)))
        }
        if r.diverted > 0 {
            out.append(CardFact(id: "diverted", label: "Diverted flights", value: PassportFacts.count(r.diverted)))
        }
        return out
    }

    // MARK: Aircraft

    static func aircraft(_ a: AircraftStats, units: DistanceUnit) -> [CardFact] {
        var out: [CardFact] = []
        if let most = a.mostFlown, most.minutes > 0 {
            out.append(CardFact(id: "time", label: "Time on this type", value: Format.minutes(Int(most.minutes))))
        }
        if let most = a.mostFlown, most.distanceKm > 0 {
            out.append(CardFact(id: "distance", label: "Distance on this type",
                                value: TravelFacts.distance(Int(most.distanceKm), units)))
        }
        if a.totalTypes >= 2 {
            out.append(CardFact(id: "types", label: "Aircraft types", value: PassportFacts.count(a.totalTypes)))
        }
        if let tail = a.tails.first, tail.flights >= habit {
            out.append(CardFact(id: "tail", label: "Most flown tail",
                                value: "\(tail.registration), \(flights(tail.flights))"))
        }
        if let seat = a.favouriteSeat, seat.flights >= habit {
            out.append(CardFact(id: "seat", label: "Favorite seat", value: "\(seat.seat), \(flights(seat.flights))"))
        }
        let positions = [a.seatPositions.window, a.seatPositions.middle, a.seatPositions.aisle].map(Int.init)
        if positions.contains(where: { $0 > 0 }) {
            out.append(CardFact(id: "positions", label: "Window / Middle / Aisle",
                                value: wholePercents(positions).map { "\($0)%" }.joined(separator: " / ")))
        }
        if let usual = usualClass(a.seatClasses) {
            out.append(CardFact(id: "class", label: "Usual class", value: UIText.localized(usual.title)))
        }
        return out
    }

    /// The class flown most, the higher one on a tie; nil when none is known.
    private static func usualClass(_ c: FlightCore.SeatClassCounts) -> SeatClass? {
        let counts: [(seatClass: SeatClass, flights: UInt32)] = [
            (.economy, c.economy), (.premiumEconomy, c.premiumEconomy), (.business, c.business), (.first, c.first),
            (.private, c.private),
        ]
        guard let most = counts.map(\.flights).max(), most > 0 else { return nil }
        return counts.last { $0.flights == most }?.seatClass
    }

    /// Each count's share in whole percent, adding up to 100: the points lost to rounding go to the largest
    /// remainders, the earlier count first on a tie. All 0 when nothing was counted.
    static func wholePercents(_ counts: [Int]) -> [Int] {
        let total = counts.reduce(0, +)
        guard total > 0 else { return counts.map { _ in 0 } }
        var out = counts.map { $0 * 100 / total }
        let byRemainder = counts.indices.sorted {
            let a = counts[$0] * 100 % total, b = counts[$1] * 100 % total
            return a != b ? a > b : $0 < $1
        }
        for i in byRemainder.prefix(100 - out.reduce(0, +)) { out[i] += 1 }
        return out
    }

    // MARK: Words

    /// The labels and phrases above, as the catalog keys them, for the test that each has its French.
    static let catalogKeys = [
        "Countries", "Domestic / International", "Longest flight", "Top route", "Top airport", "Top airline",
        "Private flights", "%lld flights", "%lld visits",
        "On time", "Worst delay", "Most time lost", "Net arrival time", "%@ late", "%@ early", "Canceled flights",
        "Diverted flights", "Private",
        "Time on this type", "Distance on this type", "Aircraft types", "Most flown tail", "Favorite seat",
        "Window / Middle / Aisle", "Usual class", "Economy", "Premium Economy", "Business", "First",
    ]

    /// What VoiceOver reads after a card's headline: "Countries, 12. Top airport, CDG, 31 visits".
    static func spoken(_ facts: [CardFact]) -> String {
        facts.map { "\(UIText.localized($0.label)), \($0.value)" }.joined(separator: ". ")
    }

    /// A card's VoiceOver value: its headline, then its lines.
    static func spoken(headline: String, _ facts: [CardFact]) -> String {
        facts.isEmpty ? headline : "\(headline). \(spoken(facts))"
    }

    /// "SFO → CDG", each side by its IATA code when known.
    private static func route(_ from: String, _ to: String, airport: (String) -> Airport?) -> String {
        "\(PassportLists.code(from, lookup: airport)) \u{2192} \(PassportLists.code(to, lookup: airport))"
    }

    private static func flights(_ n: UInt32) -> String { YearInReviewFacts.times(Int(n)) }
}

/// A card's lines under a hairline: label on the left, value on the right, or under its label when the two
/// do not fit on one line. At accessibility text sizes both may wrap instead of being cut.
struct CardFactList: View {
    var facts: [CardFact]
    /// The values' colour.
    var ink: Color
    /// The labels' colour.
    var soft: Color

    var body: some View {
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(soft.opacity(0.25)).frame(height: 1)
                    .scaledPadding(.bottom, 12)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(facts) { row($0) }
                }
            }
            .scaledPadding(.top, 16)
        }
    }

    private func row(_ fact: CardFact) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                label(fact)
                Spacer(minLength: 12)
                value(fact)
            }
            VStack(alignment: .leading, spacing: 1) {
                label(fact)
                value(fact).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ fact: CardFact) -> some View {
        Text(ui: fact.label).scaledFont(15).foregroundStyle(soft).lineLimitUnlessLargeText(1)
    }

    private func value(_ fact: CardFact) -> some View {
        Text(verbatim: fact.value)
            .scaledFont(15, weight: .semibold)
            .monospacedDigit()
            .rollingDigits()
            .foregroundStyle(ink)
            .lineLimitUnlessLargeText(1)
    }
}
