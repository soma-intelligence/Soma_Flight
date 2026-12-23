import Foundation
import Testing
import FlightActivityKit
@testable import FlightKit

/// Answers with a freshly decoded copy each time, as the server does: equal, never the same storage.
private actor BenchHistory: HistoryService {
    private var copies: [[PastFlight]]
    init(flights: [PastFlight]) {
        let data = try! JSONEncoder().encode(flights)
        copies = (0..<9).map { _ in try! JSONDecoder().decode([PastFlight].self, from: data) }
    }
    func pastFlights() async throws(APIError) -> [PastFlight] { copies.removeFirst() }
    func export(_ format: ExportFormat) async throws(APIError) -> Data { Data() }
}

/// CPU time of the work screens repeat: this thread's own time, so a busy Mac does not change it. Run alone:
/// `SOMA_BENCH=1 swift test --no-parallel --filter HotPathBenchmarks`.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["SOMA_BENCH"] != nil))
struct HotPathBenchmarks {
    static func cpu() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }

    /// Median CPU milliseconds of `runs` calls.
    static func median(_ name: String, runs: Int = 9, _ work: () -> Void) {
        work()
        let samples = (0..<runs).map { _ in let s = cpu(); work(); return cpu() - s }.sorted()
        print("BENCH \(name): \(samples[runs / 2].formatted(.number.precision(.fractionLength(4)))) ms")
    }

    static func history(_ count: Int) -> [PastFlight] {
        let airports = AirportDirectory.bundled().all.filter { $0.iata != nil }
        let airlines = ReferenceData.bundled().airlines
        return (0..<count).map { i in
            let from = airports[(i * 37) % airports.count], to = airports[(i * 53 + 11) % airports.count]
            let airline = airlines[(i * 7) % 40]
            return PastFlight(date: Date(timeIntervalSince1970: 1_300_000_000 + Double(i) * 86_400 * (count < 100 ? 40 : 4)),
                              ident: "\(airline.iata ?? airline.id)\(100 + i)", originIcao: from.id, destinationIcao: to.id,
                              airline: airline.name, aircraftType: ["A320", "B738", "A359", "B77W"][i % 4],
                              registration: "F-G\(i % 90)", distanceKm: 500 + i, blockMinutes: 90 + i % 400,
                              delayMinutes: i % 70, originTz: from.tz)
        }
    }

    @Test func dates() {
        let now = Date.now, zones = ["America/Los_Angeles", "Europe/Paris", "Asia/Tokyo"].map { TimeZone(identifier: $0)! }
        Self.median("Format.clock x1000") { for i in 0..<1000 { _ = Format.clock(now.addingTimeInterval(Double(i % 60) * 60), zones[i % 3], .h12) } }
        Self.median("uiLocale x1000") { for _ in 0..<1000 { _ = FlightActivityDisplay.uiLocale } }
        Self.median("Format.ago x1000") { for i in 0..<1000 { _ = Format.ago(now.addingTimeInterval(-Double(i % 60) * 60 - 60), now: now) } }
        Self.median("Format.ident x1000") { for _ in 0..<1000 { _ = Format.ident("UA1527") } }
        Self.median("localTime x1000") { for i in 0..<1000 { _ = localTime(now.addingTimeInterval(Double(i % 60) * 60), in: zones[i % 3], style: .h24) } }
    }

    @Test(arguments: [41, 1000]) func passport(_ count: Int) async {
        let flights = Self.history(count)
        let store = PassportStore(history: BenchHistory(flights: flights), cache: nil, airports: AirportDirectory.bundled().lookup)
        await store.load()
        let years = store.years
        Self.median("Passport \(count): year chip") {
            store.year = store.year == years[0] ? years[1] : years[0]
        }
        store.year = nil
        Self.median("Passport \(count): emissions + schengen") { _ = store.emissions; _ = store.schengen(on: .now) }
        Self.median("Passport \(count): mostDelayed + ranks") { _ = store.mostDelayed; _ = store.runnersUp(); _ = store.mostFlownAirline }
        var refresh: [Double] = []
        for _ in 0..<7 {
            let s = Self.cpu(); await store.load(); refresh.append(Self.cpu() - s)
        }
        print("BENCH Passport \(count): refresh, nothing new: \(refresh.sorted()[3].formatted(.number.precision(.fractionLength(4)))) ms")
    }

    @Test func search() {
        let s = SearchSuggester.bundled()
        for q in ["s", "san", "san fran", "londn", "paris to new"] {
            Self.median("Search \"\(q)\"") { _ = s.suggest(q) }
            Self.median("Search reads \"\(q)\"") { _ = SearchIntent.parse(q, now: .now, tz: .current, monthFirst: false, suggester: s) }
        }
    }

    /// The labels as they were worked out until 22 December 2026: one call into the core per pair.
    static func labelHiddenBefore(_ airports: [Airport]) -> Set<String> {
        var shown: [Airport] = []
        var hidden: Set<String> = []
        for a in airports {
            if shown.contains(where: { distanceKm($0.coordinate, a.coordinate) < GlobeContent.labelSpacingKm }) {
                hidden.insert(a.id)
            } else {
                shown.append(a)
            }
        }
        return hidden
    }

    /// What the globe costs on the main thread: the arcs of a tab, one map body, the camera on an open flight.
    @Test(arguments: [41, 1000]) func globe(_ count: Int) {
        let lookup = AirportDirectory.bundled().lookup, flights = Self.history(count)
        let content = GlobeContent.past(flights, lookup: lookup)
        print("BENCH Globe \(count): \(content.routes.count) arcs, \(content.airports.count) airports")
        Self.median("Globe \(count): build the Passport's arcs") { _ = GlobeContent.past(flights, lookup: lookup) }
        Self.median("Globe \(count): labels before") { _ = Self.labelHiddenBefore(content.airports) }
        Self.median("Globe \(count): labels after") { _ = GlobeContent.labelHidden(content.airports) }
        Self.median("Globe \(count): one map body, nothing open") {
            _ = GlobeLayers(routes: content.routes, planes: [], airports: content.airports, isolation: nil, fade: 1)
        }
        let iso = GlobeIsolation(route: content.routes[0], airports: Array(content.airports.prefix(2)))
        Self.median("Globe \(count): one map body, fading") {
            _ = GlobeLayers(routes: content.routes, planes: [], airports: content.airports, isolation: iso, fade: 0.5)
        }
    }

    @Test func openFlight() throws {
        let lookup = AirportDirectory.bundled().lookup
        let sfo = try #require(lookup("KSFO")), cdg = try #require(lookup("LFPG"))
        Self.median("Route SFO-CDG") { _ = Route(from: sfo.coordinate, to: cdg.coordinate, level: .onTime, isPast: false) }
        let route = Route(from: sfo.coordinate, to: cdg.coordinate, level: .onTime, isPast: false)
        Self.median("Camera SFO-CDG") { _ = GlobeMap.camera(for: .route(route), in: .phone) }
    }

    /// The tables a launch reads before the home can show.
    @Test func launchTables() {
        Self.median("Launch: airports.tsv", runs: 5) { _ = AirportDirectory.loadBundled() }
        Self.median("Launch: reference lists", runs: 5) { _ = ReferenceData.load() }
    }

    @Test func reference() {
        let r = ReferenceData.bundled()
        Self.median("airline by name x1000") { for _ in 0..<1000 { _ = r.airline("Air France") } }
        Self.median("livery x1000") { for _ in 0..<1000 { _ = r.livery("AFR") } }
        let d = AirportDirectory.bundled()
        Self.median("airport lookup x1000") { for _ in 0..<1000 { _ = d.lookup("KSFO") } }
        Self.median("UIText x1000") { for _ in 0..<1000 { _ = UIText.localized("Upcoming") } }
    }
}
