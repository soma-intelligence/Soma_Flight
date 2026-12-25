import SwiftUI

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

    /// "SFO → CDG", each side by its IATA code when known.
    private static func route(_ from: String, _ to: String, airport: (String) -> Airport?) -> String {
        "\(PassportLists.code(from, lookup: airport)) \u{2192} \(PassportLists.code(to, lookup: airport))"
    }

    private static func flights(_ n: UInt32) -> String { YearInReviewFacts.times(Int(n)) }
}
