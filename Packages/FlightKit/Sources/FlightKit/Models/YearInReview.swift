import CoreLocation
import Foundation
import FlightCore

/// One year of the history as its passport tells it: how far, the longest flight against the shortest, the
/// airports, the airlines and the airport used most, each against the year before. Pure: the same flights,
/// year and clock give the same review. The counts come from the Rust core (`computePassport`,
/// `computePassportDetail`), so they agree with the Passport. Nothing here leaves the device: the pages are
/// drawn on the phone and shared only when the traveller shares them.
public struct YearInReview: Sendable, Equatable {
    /// The pages between the opening spread and the closing one, in their order.
    public enum Page: String, CaseIterable, Sendable, Identifiable {
        case world, longest, airports, airlines, home
        public var id: String { rawValue }
    }

    /// One flight of the year, for the longest and the shortest.
    public struct Leg: Sendable, Equatable {
        public var originIcao: String
        public var destinationIcao: String
        public var distanceKm: Int
        /// Gate to gate, nil when the times are not known.
        public var minutes: Int?
    }

    public struct Route: Sendable, Equatable {
        public var originIcao: String
        public var destinationIcao: String
        public var flights: Int
    }

    public struct AirlineCount: Sendable, Equatable {
        /// ICAO code as the store maps it.
        public var code: String
        public var flights: Int
    }

    /// The airport used most, and where its flights went or came from.
    public struct Home: Sendable, Equatable {
        public struct Spoke: Sendable, Equatable {
            public var icao: String
            public var flights: Int
            /// From the airport, in degrees clockwise from north, along the great circle.
            public var bearing: Double
            public var distanceKm: Double
        }

        public var icao: String
        /// Flights that left from it or landed there.
        public var flights: Int
        /// Most flown first.
        public var spokes: [Spoke]
    }

    /// The year before, for "3 more than last year".
    public struct Previous: Sendable, Equatable {
        public var distanceKm: Int
        public var airports: Int
        public var airlines: Int
    }

    public var year: Int
    /// True for the current year: its figures are "so far".
    public var isSoFar: Bool
    /// Flights counted (canceled ones are not).
    public var flights: Int
    public var longHaul: Int
    public var distanceKm: Int
    /// The distance over the Earth's circumference (the core's ratio).
    public var earthLaps: Double
    /// Time flown, gate to gate where known (the Passport's flight time).
    public var flightMinutes: Int
    /// Countries visited, ISO 3166-1 alpha-2, most flown first.
    public var countries: [String]
    /// Airports visited, ICAO, most visited first.
    public var airports: [String]
    /// Most flown first.
    public var airlines: [AirlineCount]
    public var longest: Leg?
    public var shortest: Leg?
    /// Every route of the year, most flown first (either way counts as its own route, as in the Passport).
    public var routes: [Route]
    public var home: Home?
    /// nil when the year before has no flight.
    public var previous: Previous?

    /// How many times the shortest flight fits in the longest; nil unless they differ.
    public var stretch: Double? {
        guard let longest, let shortest, shortest.distanceKm > 0 else { return nil }
        let ratio = Double(longest.distanceKm) / Double(shortest.distanceKm)
        return ratio >= 1.05 ? ratio : nil
    }

    /// The pages that have something to say.
    public var pages: [Page] {
        Page.allCases.filter { page in
            switch page {
            case .world, .airports: true
            case .longest: stretch != nil
            case .airlines: !airlines.isEmpty
            case .home: !(home?.spokes.isEmpty ?? true)
            }
        }
    }

    /// Years with at least one flight the review counts (canceled flights alone make no review), newest first.
    public static func years(_ flights: [PastFlight]) -> [Int] {
        Array(Set(flights.filter { $0.status != .canceled }.map(\.localYear))).sorted(by: >)
    }

    /// The review of `year`, nil when the year has no flight to count. `flights` are the history as the
    /// store maps it (`PassportStore.allFlights`: airlines as ICAO codes, countries filled in); a raw
    /// history works too, it is mapped again here.
    /// - Parameters:
    ///   - now: what "so far" is measured against, in `timeZone`.
    public static func make(_ flights: [PastFlight], year: Int, now: Date, timeZone: TimeZone = .current,
                            reference: ReferenceData = .bundled(),
                            airport: ((String) -> Airport?)? = nil) -> YearInReview? {
        let airport = airport ?? PassportStore.bundledAirports
        let mapped = PassportStore.mapped(flights, reference: reference, airport: airport).filter { $0.status != .canceled }
        let inYear = mapped.filter { $0.localYear == year }
        guard !inYear.isEmpty else { return nil }
        let core = inYear.map(\.coreFlight)
        let stats = PassportStats.compute(core: core, year: year)
        guard stats.flights > 0 else { return nil }
        let countries = reference.countries.map(\.coreInfo)
        let detail = FlightCore.computePassportDetail(flights: core, year: Int32(year), countries: countries)
        let before = mapped.filter { $0.localYear == year - 1 }.map(\.coreFlight)
        let last = before.isEmpty ? nil
            : FlightCore.computePassportDetail(flights: before, year: Int32(year - 1), countries: countries)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func leg(_ r: FlightRef?) -> Leg? {
            guard let r, r.distanceKm > 0 else { return nil }
            return Leg(originIcao: r.originIcao, destinationIcao: r.destinationIcao, distanceKm: Int(r.distanceKm),
                       minutes: r.blockMinutes.map(Int.init))
        }
        let routes = detail.routesByFlights.compactMap { t -> Route? in
            let parts = t.key.split(separator: "-").map(String.init)
            guard parts.count == 2 else { return nil }
            return Route(originIcao: parts[0], destinationIcao: parts[1], flights: Int(t.flights))
        }
        return YearInReview(
            year: year, isSoFar: calendar.component(.year, from: now) == year, flights: stats.flights,
            longHaul: stats.longHaul, distanceKm: stats.distanceKm, earthLaps: detail.earthRatio,
            flightMinutes: Int(detail.flightMinutes), countries: detail.countries.map(\.iso2),
            airports: detail.airports.map(\.icao),
            airlines: detail.airlinesByFlights.map { AirlineCount(code: $0.key, flights: Int($0.flights)) },
            longest: leg(detail.longestByDistance), shortest: leg(detail.shortestByDistance), routes: routes,
            home: home(routes, airport: airport),
            previous: last.map { Previous(distanceKm: Int($0.distanceKm), airports: $0.airports.count, airlines: $0.airlinesByFlights.count) })
    }

    /// The airport on the most flights of the year (then by code), with its spokes.
    private static func home(_ routes: [Route], airport: (String) -> Airport?) -> Home? {
        var used: [String: Int] = [:]
        for r in routes { for icao in Set([r.originIcao, r.destinationIcao]) { used[icao, default: 0] += r.flights } }
        guard let top = used.min(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }),
              let here = airport(top.key) else { return nil }
        var ends: [String: Int] = [:]
        for r in routes where r.originIcao != r.destinationIcao {
            if r.originIcao == top.key { ends[r.destinationIcao, default: 0] += r.flights }
            if r.destinationIcao == top.key { ends[r.originIcao, default: 0] += r.flights }
        }
        let spokes = ends.compactMap { icao, flights -> Home.Spoke? in
            guard let there = airport(icao) else { return nil }
            let from = CLLocationCoordinate2D(latitude: here.lat, longitude: here.lon)
            let to = CLLocationCoordinate2D(latitude: there.lat, longitude: there.lon)
            return Home.Spoke(icao: icao, flights: flights, bearing: RouteEstimator.bearing(from, to), distanceKm: RouteEstimator.distanceKm(from, to))
        }
        func ahead(_ a: Home.Spoke, _ b: Home.Spoke) -> Bool { a.flights != b.flights ? a.flights > b.flights : a.icao < b.icao }
        return Home(icao: top.key, flights: top.value, spokes: spokes.sorted(by: ahead))
    }
}

/// The passport's words, English source with French in Localizable.xcstrings.
enum YearInReviewFacts {
    /// "Your 2026 Passport".
    static func title(_ year: Int) -> String { String(localized: "Your \(String(year)) Passport", bundle: .main) }

    /// "Ada Lovelace's 2026 Passport", or the plain title for a traveller with no name.
    static func owner(_ name: String?, year: Int) -> String {
        guard let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return title(year) }
        return String(localized: "\(name)'s \(String(year)) Passport", bundle: .main)
    }

    /// Settings' row: "2026 So Far" for the current year, "2025 in Review" otherwise.
    static func entry(year: Int, soFar: Bool) -> String {
        soFar ? String(localized: "\(String(year)) So Far", bundle: .main)
            : String(localized: "\(String(year)) in Review", bundle: .main)
    }

    /// "2026 SOMA FLIGHT PASSPORT", "ALL-TIME SOMA FLIGHT PASSPORT".
    static func heading(_ year: Int?) -> String {
        let scope = year.map { String($0) } ?? String(localized: "All-Time", bundle: .main)
        return String(localized: "\(scope) Soma Flight Passport", bundle: .main).uppercased()
    }

    /// The word on the cover of the passports of three countries: not translated.
    static let languages = "PASSPORT \u{00B7} PASSEPORT \u{00B7} PASAPORTE"
    static let brand = "SOMA FLIGHT"

    static func longHauls(_ n: Int) -> String? {
        switch n {
        case 0: nil
        case 1: String(localized: "1 long haul", bundle: .main)
        default: String(localized: "\(n) long hauls", bundle: .main)
        }
    }

    /// "12,400 km more than last year", "Same as last year"; nil with no year before.
    static func distanceChange(_ r: YearInReview, _ unit: DistanceUnit) -> String? {
        guard let before = r.previous?.distanceKm else { return nil }
        let change = r.distanceKm - before
        guard change != 0 else { return same }
        let far = TravelFacts.distance(abs(change), unit)
        return change > 0 ? String(localized: "\(far) more than last year", bundle: .main)
            : String(localized: "\(far) less than last year", bundle: .main)
    }

    /// "2 more than last year", "1 fewer than last year".
    static func countChange(_ now: Int, _ before: Int?) -> String? {
        guard let before else { return nil }
        let change = now - before
        guard change != 0 else { return same }
        return change > 0 ? String(localized: "\(change) more than last year", bundle: .main)
            : String(localized: "\(-change) fewer than last year", bundle: .main)
    }

    private static var same: String { String(localized: "Same as last year", bundle: .main) }

    static func airports(_ n: Int) -> String {
        n == 1 ? String(localized: "airport", bundle: .main) : String(localized: "airports", bundle: .main)
    }

    static func airlines(_ n: Int) -> String {
        n == 1 ? String(localized: "airline", bundle: .main) : String(localized: "airlines", bundle: .main)
    }

    /// The typed line under the globe.
    static func worldLine(_ laps: Double) -> String {
        let value = PassportFacts.multiple(laps)
        return laps < 0.95 ? String(localized: "\(value) of the way around the Earth. The rest can wait.", bundle: .main)
            : String(localized: "\(value) times around the Earth, most of it sitting down.", bundle: .main)
    }

    static func airportsLine(_ n: Int) -> String {
        n <= 3 ? String(localized: "You know these security lines by heart.", bundle: .main)
            : String(localized: "One traveler, \(n) ways to lose a charger.", bundle: .main)
    }

    static func airlinesLine(_ n: Int) -> String {
        n == 1 ? String(localized: "Loyal, or just used to the snacks.", bundle: .main)
            : String(localized: "Same sky, \(n) safety videos.", bundle: .main)
    }

    /// "14 flights left or landed here".
    static func homeLine(_ n: Int) -> String {
        n == 1 ? String(localized: "1 flight left or landed here", bundle: .main)
            : String(localized: "\(n) flights left or landed here", bundle: .main)
    }

    /// "16h 40m" gate to gate.
    static func duration(_ minutes: Int) -> String {
        TravelFacts.flightTime(.seconds(Int64(minutes) * 60))
    }

    static func times(_ n: Int) -> String {
        n == 1 ? String(localized: "1 flight", bundle: .main) : String(localized: "\(n) flights", bundle: .main)
    }

    static func fileName(_ page: String, year: Int) -> String { "Soma Flight Passport \(year) \(page).png" }
}
