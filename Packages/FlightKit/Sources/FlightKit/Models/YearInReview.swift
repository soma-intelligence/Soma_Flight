import CoreLocation
import Foundation
import FlightCore

/// One year of the history, or all of it, as its passport tells it: how far, how long, the longest flight
/// against the shortest, the countries, the airports, the airlines, the aircraft, the time lost and the
/// airport used most, some against the year before. Pure: the same flights, year and clock give the same
/// review. The counts come from the Rust core (`computePassport`, `computePassportDetail`,
/// `computeAircraftStats`) and from `DelayReport`, so they agree with the Passport. Nothing here leaves the device: the pages are
/// drawn on the phone and shared only when the traveller shares them.
public struct YearInReview: Sendable, Equatable {
    /// The pages between the opening spread and the closing one, in their order. `moments` holds the
    /// traveller's own photos, which the review does not know about: the screen adds it when there are any.
    public enum Page: String, CaseIterable, Sendable, Identifiable {
        case world, time, longest, stamps, airports, airlines, aircraft, delays, home, moments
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

    /// A country's stamp: where and when the traveller first came in, or went out for one they only left.
    public struct Stamp: Sendable, Equatable {
        /// ISO 3166-1 alpha-2.
        public var country: String
        /// The airport it was stamped at, ICAO.
        public var icao: String
        /// The day at that airport.
        public var day: DateComponents
        public var isArrival: Bool
        /// The history has earlier years, and this country is in none of them.
        public var isNew: Bool
    }

    /// The days flown, a row per month of the year, or a row of months per year for the whole history.
    public struct Diary: Sendable, Equatable {
        public struct Row: Sendable, Equatable {
            /// A month, 1 to 12, or a year.
            public var label: Int
            /// Flights per day of the month, or per month of the year.
            public var flights: [Int]
        }

        public var rows: [Row]
        /// Days with at least one departure.
        public var days: Int
        /// The month (1 to 12) or the year with the most flights; nil when two share the lead.
        public var busiest: Int?
    }

    public struct TypeCount: Sendable, Equatable {
        /// ICAO type designator.
        public var icao: String
        public var flights: Int
        /// The airline flown most often on it, ICAO: whose livery its picture wears.
        public var airline: String?
    }

    /// One aircraft flown more than once, by its registration.
    public struct Tail: Sendable, Equatable {
        public var registration: String
        public var flights: Int
    }

    /// How late the arrivals were, over the flights whose arrival is known.
    public struct Punctuality: Sendable, Equatable {
        /// Minutes against the timetable, early below zero, in the order they were flown.
        public var arrivals: [Int]
        /// Landed less than 15 minutes late.
        public var onTime: Int
        /// The late arrivals' minutes, summed as the Delay Report does.
        public var lostMinutes: Int
        public var worst: Leg?
        public var worstMinutes: Int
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

    /// nil: the whole history.
    public var year: Int?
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
    /// One per country, in the order they were earned.
    public var stamps: [Stamp]
    public var diary: Diary
    /// Aircraft types, most flown first; empty when no flight says.
    public var types: [TypeCount]
    /// The aircraft flown most often, nil when none came back.
    public var tail: Tail?
    /// nil when no arrival is known.
    public var punctuality: Punctuality?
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

    /// The pages that have something to say; the photos are the screen's to add (`pages(photos:)`).
    public var pages: [Page] { pages(photos: false) }

    public func pages(photos: Bool) -> [Page] {
        Page.allCases.filter { page in
            switch page {
            case .world, .airports: true
            case .time: flightMinutes > 0
            case .longest: stretch != nil
            case .stamps: !stamps.isEmpty
            case .airlines: !airlines.isEmpty
            case .aircraft: !types.isEmpty
            case .delays: punctuality != nil
            case .home: !(home?.spokes.isEmpty ?? true)
            case .moments: photos
            }
        }
    }

    /// Countries of this year the traveller had never flown to or from.
    public var newCountries: Int { stamps.count(where: \.isNew) }

    /// Years with at least one flight the review counts (canceled flights alone make no review), newest first.
    public static func years(_ flights: [PastFlight]) -> [Int] {
        Array(Set(flights.filter { $0.status != .canceled }.map(\.localYear))).sorted(by: >)
    }

    /// The review of `year`, or of the whole history for nil; nil when there is no flight to count. `flights` are the history as the
    /// store maps it (`PassportStore.allFlights`: airlines as ICAO codes, countries filled in); a raw
    /// history works too, it is mapped again here.
    /// - Parameters:
    ///   - now: what "so far" is measured against, in `timeZone`.
    public static func make(_ flights: [PastFlight], year: Int?, now: Date, timeZone: TimeZone = .current,
                            reference: ReferenceData = .bundled(),
                            airport: ((String) -> Airport?)? = nil) -> YearInReview? {
        let airport = airport ?? PassportStore.bundledAirports
        let mapped = PassportStore.mapped(flights, reference: reference, airport: airport).filter { $0.status != .canceled }
        let inYear = mapped.filter { year == nil || $0.localYear == year }
        guard !inYear.isEmpty else { return nil }
        let core = inYear.map(\.coreFlight)
        let stats = PassportStats.compute(core: core, year: year)
        guard stats.flights > 0 else { return nil }
        let countries = reference.countries.map(\.coreInfo)
        let detail = FlightCore.computePassportDetail(flights: core, year: year.map(Int32.init), countries: countries)
        let before = year.map { y in mapped.filter { $0.localYear == y - 1 }.map(\.coreFlight) } ?? []
        let last = before.isEmpty ? nil
            : FlightCore.computePassportDetail(flights: before, year: year.map { Int32($0 - 1) }, countries: countries)
        let aircraft = FlightCore.computeAircraftStats(flights: core, year: year.map(Int32.init), types: reference.types.map(\.coreTypeInfo),
                                                       facts: [], asOf: Int64(now.timeIntervalSince1970))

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
            stamps: stamps(inYear, earlier: year.map { y in mapped.filter { $0.localYear < y } } ?? [], airport: airport),
            diary: diary(inYear, year: year),
            types: aircraft.typesByFlights.map { TypeCount(icao: $0.icaoType, flights: Int($0.flights),
                                                              airline: PassportPicks.topAirline(for: $0.icaoType, in: inYear)) },
            tail: aircraft.tails.max { ($0.flights, $1.registration) < ($1.flights, $0.registration) }
                .flatMap { $0.flights > 1 ? Tail(registration: $0.registration, flights: Int($0.flights)) : nil },
            punctuality: punctuality(inYear, year: year),
            longest: leg(detail.longestByDistance), shortest: leg(detail.shortestByDistance), routes: routes,
            home: home(routes, airport: airport),
            previous: last.map { Previous(distanceKm: Int($0.distanceKm), airports: $0.airports.count, airlines: $0.airlinesByFlights.count) })
    }

    // MARK: Countries

    private static func stamps(_ flights: [PastFlight], earlier: [PastFlight], airport: (String) -> Airport?) -> [Stamp] {
        let known = Set(earlier.flatMap { [$0.originCountry, $0.destinationCountry].compactMap { $0 } })
        var stamped: [String: Stamp] = [:], order: [String] = []
        func stamp(_ country: String?, _ icao: String, at: Date, zone: TimeZone, arrival: Bool) {
            guard let country, !country.isEmpty else { return }
            // An arrival replaces the way out of a country the traveller had only left so far.
            if let held = stamped[country], held.isArrival || !arrival { return }
            if stamped[country] == nil { order.append(country) }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            stamped[country] = Stamp(country: country, icao: icao, day: calendar.dateComponents([.year, .month, .day], from: at),
                                     isArrival: arrival, isNew: !earlier.isEmpty && !known.contains(country))
        }
        for f in flights.sorted(by: { $0.date < $1.date }) {
            let from = f.originTz.flatMap(TimeZone.init(identifier:)) ?? airport(f.originIcao)?.timeZone ?? .gmt
            stamp(f.originCountry, f.originIcao, at: f.date, zone: from, arrival: false)
            // With no flight time, the day it left stands for the day it landed.
            let landed = f.blockMinutes.map { f.date.addingTimeInterval(Double($0) * 60) }
            stamp(f.destinationCountry, f.destinationIcao, at: landed ?? f.date,
                  zone: landed == nil ? from : airport(f.destinationIcao)?.timeZone ?? from, arrival: true)
        }
        return order.compactMap { stamped[$0] }
    }

    // MARK: Days

    private static func diary(_ flights: [PastFlight], year: Int?) -> Diary {
        var calendar = Calendar(identifier: .gregorian)
        var perDay: [DateComponents: Int] = [:]
        for f in flights {
            calendar.timeZone = f.originTz.flatMap(TimeZone.init(identifier:)) ?? .gmt
            let day = calendar.dateComponents([.year, .month, .day], from: f.date)
            perDay[DateComponents(year: day.year, month: day.month, day: day.day), default: 0] += 1
        }
        var rows: [Diary.Row]
        if let year {
            calendar.timeZone = .gmt
            rows = (1...12).map { month in
                let days = calendar.date(from: DateComponents(year: year, month: month, day: 1)).flatMap { calendar.range(of: .day, in: .month, for: $0)?.count } ?? 31
                return Diary.Row(label: month, flights: Array(repeating: 0, count: days))
            }
        } else {
            let years = perDay.keys.compactMap(\.year)
            rows = ((years.min() ?? 0)...(years.max() ?? 0)).map { Diary.Row(label: $0, flights: Array(repeating: 0, count: 12)) }
        }
        for (day, n) in perDay {
            guard let y = day.year, let m = day.month, let d = day.day else { continue }
            let row = year == nil ? y - rows[0].label : m - 1, column = year == nil ? m - 1 : d - 1
            if rows.indices.contains(row), rows[row].flights.indices.contains(column) { rows[row].flights[column] += n }
        }
        let sums = rows.map { $0.flights.reduce(0, +) }, most = sums.max() ?? 0
        let leaders = sums.indices.filter { sums[$0] == most }
        return Diary(rows: rows, days: perDay.count, busiest: leaders.count == 1 && rows.count > 1 ? rows[leaders[0]].label : nil)
    }

    // MARK: Delays

    private static func punctuality(_ flights: [PastFlight], year: Int?) -> Punctuality? {
        let report = DelayReport.compute(flights, year: year)
        guard report.withTimes > 0 else { return nil }
        return Punctuality(
            arrivals: flights.sorted { $0.date < $1.date }.compactMap(DelayReport.arrivalDelay),
            onTime: report.count(.early) + report.count(.onTime), lostMinutes: report.lostMinutes,
            worst: report.worst.map { Leg(originIcao: $0.flight.originIcao, destinationIcao: $0.flight.destinationIcao,
                                          distanceKm: $0.flight.distanceKm, minutes: $0.flight.blockMinutes) },
            worstMinutes: report.worst?.minutes ?? 0)
    }

    // MARK: Main airport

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
    /// "Your 2026 Passport", "Your Passport" for the whole history.
    static func title(_ year: Int?) -> String {
        guard let year else { return String(localized: "Your Passport", bundle: .main) }
        return String(localized: "Your \(String(year)) Passport", bundle: .main)
    }

    /// "Ada Lovelace's 2026 Passport", or the plain title for a traveller with no name.
    static func owner(_ name: String?, year: Int?) -> String {
        guard let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return title(year) }
        guard let year else { return String(localized: "\(name)'s Passport", bundle: .main) }
        return String(localized: "\(name)'s \(String(year)) Passport", bundle: .main)
    }

    /// What the cover is stamped with: "2026", or the years the whole history spans, "2019 - 2026".
    static func mark(_ year: Int?, years: [Int]) -> String {
        if let year { return String(year) }
        guard let first = years.min(), let last = years.max() else { return "" }
        return first == last ? String(first) : "\(first) - \(last)"
    }

    /// The words over the closing spread: a year is over from December, as the season has it.
    static func closing(_ year: Int?, now: Date) -> String {
        guard let year else { return String(localized: "That's every flight so far", bundle: .main) }
        let current = Calendar(identifier: .gregorian).component(.year, from: now)
        return year == current && YearPassportSeason.year(at: now) != year ? String(localized: "That's your \(String(year)) so far", bundle: .main)
            : String(localized: "That was your \(String(year))", bundle: .main)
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

    // MARK: Time

    static func daysFlown(_ n: Int) -> String {
        n == 1 ? String(localized: "1 day with a flight", bundle: .main) : String(localized: "\(n) days with a flight", bundle: .main)
    }

    /// "March was your busiest month.", "2024 was your busiest year."; nil when nothing leads.
    static func busiestLine(_ diary: YearInReview.Diary, year: Int?) -> String? {
        guard let busiest = diary.busiest else { return nil }
        if year == nil { return String(localized: "\(String(busiest)) was your busiest year.", bundle: .main) }
        return String(localized: "\(month(busiest)) was your busiest month.", bundle: .main)
    }

    /// "March" as a sentence starts with it: French writes its months in lower case elsewhere.
    static func month(_ n: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = FlightActivityDisplay.uiLocale
        guard calendar.standaloneMonthSymbols.indices.contains(n - 1) else { return "" }
        let name = calendar.standaloneMonthSymbols[n - 1]
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "M" on the diary's rows.
    static func monthInitial(_ n: Int) -> String { String(month(n).prefix(1)) }

    // MARK: Countries

    static func countries(_ n: Int) -> String {
        n == 1 ? String(localized: "country", bundle: .main) : String(localized: "countries", bundle: .main)
    }

    static func newCountries(_ n: Int) -> String? {
        switch n {
        case 0: nil
        case 1: String(localized: "1 for the first time", bundle: .main)
        default: String(localized: "\(n) for the first time", bundle: .main)
        }
    }

    /// "12 MAR 2026", the way a stamp dates.
    static func stampDate(_ day: DateComponents) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = FlightActivityDisplay.uiLocale
        guard let y = day.year, let m = day.month, let d = day.day, calendar.shortStandaloneMonthSymbols.indices.contains(m - 1) else { return "" }
        let month = calendar.shortStandaloneMonthSymbols[m - 1].replacingOccurrences(of: ".", with: "")
        return "\(d < 10 ? "0" : "")\(d) \(month) \(y)".uppercased()
    }

    // MARK: Aircraft

    static func types(_ n: Int) -> String {
        n == 1 ? String(localized: "aircraft type", bundle: .main) : String(localized: "aircraft types", bundle: .main)
    }

    static func tailLine(_ tail: YearInReview.Tail) -> String {
        String(localized: "\(tail.registration) came back for you: \(tail.flights) flights on the same plane.", bundle: .main)
    }

    // MARK: Delays

    /// "9 of 12 on time".
    static func onTime(_ p: YearInReview.Punctuality) -> String {
        String(localized: "\(p.onTime) of \(p.arrivals.count) on time", bundle: .main)
    }

    /// "Paris to San Francisco landed 1h 52m late."
    static func worstLine(_ p: YearInReview.Punctuality, city: (String) -> String) -> String {
        guard let worst = p.worst else { return String(localized: "Not one minute late.", bundle: .main) }
        let route = ScreenFormat.route(city(worst.originIcao), city(worst.destinationIcao))
        return String(localized: "The latest: \(route), \(duration(p.worstMinutes)) behind.", bundle: .main)
    }

    static func fileName(_ page: String, year: Int?, type: String = "png") -> String {
        "Soma Flight Passport \(year.map { String($0) } ?? "All-Time") \(page).\(type)"
    }
}
