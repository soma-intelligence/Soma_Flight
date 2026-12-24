import FlightImportKit
import Foundation
import Synchronization
import Testing
@testable import FlightKit

/// The search answers from what it already knows before it asks again (FL-46): an answer narrows as the
/// text gets more precise, comes back at once when the text does, and a dead service still lets a flight in.
@Suite @MainActor struct SearchNarrowingTests {
    typealias R = SearchRoutingTests

    /// A store on a clock the test moves.
    static func store(_ flights: any FlightService, _ schedules: (any ScheduleService)? = RecordingSchedules(),
                      clock: Clock = Clock(R.now)) -> SearchStore {
        let s = schedules.map { SearchStore(flights: flights, schedules: $0, now: { clock.now }) }
            ?? SearchStore(flights: flights, now: { clock.now })
        s.timeZone = R.paris
        s.monthFirst = false
        s.date = clock.now
        s.liveDelay = .milliseconds(20)
        return s
    }

    final class Clock: Sendable {
        private let at: Mutex<Date>
        init(_ d: Date) { at = Mutex(d) }
        var now: Date { at.withLock { $0 } }
        func pass(_ s: TimeInterval) { at.withLock { $0 += s } }
    }

    nonisolated static func board(_ q: FlightQuery) -> [Flight] {
        guard case .route(let o, let d, _) = q else { return [] }
        return [("AF6", 8, "AFR"), ("DL263", 11, "DAL"), ("AF8", 18, "AFR"), ("AF10", 21, "AFR")].map {
            R.flight($0.0, o, d, out: R.at(1, $0.1), operator: $0.2)
        }
    }

    // MARK: Narrowing

    @Test func anAirlineTypedAfterARouteNarrowsItWithoutACall() async {
        let flights = RecordingFlights { Self.board($0) }
        let s = Self.store(flights)
        s.text = "CDG JFK"
        await s.search()
        #expect(R.idents(s) == ["AF6", "DL263", "AF8", "AF10"])
        s.text = "CDG JFK Delta"
        s.textChanged()
        #expect(R.idents(s) == ["DL263"])
        s.text = "CDG JFK Air France"
        s.textChanged()
        #expect(R.idents(s) == ["AF6", "AF8", "AF10"])
        try? await Task.sleep(for: .milliseconds(80))
        #expect(flights.queries.count == 1)
    }

    @Test func aTimeLimitKeepsWhatFitsIt() async {
        let flights = RecordingFlights { Self.board($0) }
        let s = Self.store(flights)
        s.text = "CDG JFK"
        await s.search()
        s.text = "CDG JFK apr\u{E8}s 17h"
        s.textChanged()
        #expect(R.idents(s) == ["AF8", "AF10"])
        s.text = "CDG JFK avant midi"
        s.textChanged()
        #expect(R.idents(s) == ["DL263", "AF6"])
        // Nothing leaves that late: the closest flights rather than an empty list.
        s.text = "CDG JFK apr\u{E8}s 23h"
        s.textChanged()
        #expect(R.idents(s).first == "AF10")
        #expect(s.items.count == 4)
        // And the screen says so, until the time goes.
        #expect(s.note == SearchStore.closestNote)
        s.text = "CDG JFK apr\u{E8}s 17h"
        s.textChanged()
        #expect(s.note == nil)
        s.text = "CDG JFK apr\u{E8}s 23h"
        await s.search()
        #expect(s.note == SearchStore.closestNote)
        #expect(s.error == nil)
        s.text = "CDG JFK"
        s.textChanged()
        #expect(s.note == nil)
    }

    @Test func aLongListOffersItsAirlines() async {
        let flights = RecordingFlights { q in
            guard case .airport("LFPG") = q else { return [] }
            return (0..<6).map { R.flight("AF\(100 + $0)", "LFPG", "KJFK", out: R.at(1, 13 + $0), operator: "AFR") }
                + (0..<3).map { R.flight("DL\(200 + $0)", "LFPG", "KATL", out: R.at(1, 14 + $0), operator: "DAL") }
        }
        let s = Self.store(flights)
        s.text = "CDG"
        await s.search()
        #expect(s.airlineChoices.map(\.id) == ["AFR", "DAL"])
        s.narrow(to: s.airlineChoices[1])
        #expect(s.items.count == 3)
        #expect(s.intent.airline?.id == "DAL")
        #expect(s.airlineChoices.isEmpty)
        #expect(flights.queries.count == 1)
    }

    // MARK: Answers kept

    @Test func anAnswerComesBackAtOnceAndIsAskedAgainOnlyOnceOld() async {
        let clock = Clock(R.now)
        let flights = RecordingFlights { Self.board($0) }
        let s = Self.store(flights, clock: clock)
        s.text = "CDG JFK"
        await s.search()
        s.text = "CDG"; s.textChanged()
        #expect(s.items.isEmpty)
        clock.pass(300)
        s.text = "CDG JFK"; s.textChanged()
        // On screen before any lookup, then refreshed by the pause.
        #expect(s.items.count == 4)
        #expect(flights.queries.count == 1)
        for _ in 0..<1500 where flights.queries.count < 2 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(flights.queries.count == 2)
        // Ten minutes on, delays and gates have moved: nothing old shows.
        s.text = "CDG"; s.textChanged()
        clock.pass(SearchStore.keepFor + 1)
        s.text = "CDG JFK"; s.textChanged()
        #expect(s.items.isEmpty)
    }

    /// "paris nan" is the start of Nantes before it is Nadi: the pause waits, return does not.
    @Test func aPlaceStillBeingTypedWaits() async {
        let flights = RecordingFlights { Self.board($0) }
        let s = Self.store(flights)
        s.text = "cdg nan"
        await s.lookUpLive()
        #expect(flights.queries.isEmpty)
        s.text = "air france cdg"
        await s.lookUpLive()
        #expect(flights.queries == [.airport("LFPG")])
    }

    // MARK: Suggestions

    @Test func suggestionsComeWithTheKeystroke() {
        let s = Self.store(RecordingFlights())
        s.text = "marr"
        s.textChanged()
        #expect(s.suggestions.top == .airport(AirportDirectory.bundled().airport("RAK")!))
    }

    @Test func aPickedRowKeepsTheDayTyped() {
        let s = Self.store(RecordingFlights())
        s.text = "paris nic demain soir"
        s.textChanged()
        let nice = s.suggestions.items(.routes)[0]
        #expect(s.pick(nice) == .searching)
        #expect(s.text == "paris NCE demain soir")
        #expect(s.intent.day == LocalDay(year: 2026, month: 11, day: 2))
        s.text = "demain air fr"
        s.textChanged()
        #expect(s.pick(s.suggestions.top!) == .filled)
        #expect(s.text == "demain AF ")
        #expect(s.intent.airline?.id == "AFR")
    }

    /// The day being typed does not empty the list, and another day than today offers no board: it opens on
    /// today's flights.
    @Test func aDayIsNoPlaceToLookFor() {
        let s = Self.store(RecordingFlights())
        s.text = "paris rom"; s.textChanged()
        let routes = s.suggestions
        #expect(!routes.items(.routes).isEmpty)
        s.text = "paris rome dem"; s.textChanged()
        #expect(!s.suggestions.items(.routes).isEmpty)
        s.text = "CDG "; s.textChanged()
        #expect(s.suggestions.all.contains { if case .board = $0 { true } else { false } })
        s.text = "CDG demain "; s.textChanged()
        #expect(!s.suggestions.all.contains { if case .board = $0 { true } else { false } })
    }

    @Test func theUsersOwnFlightOpens() async {
        let s = Self.store(RecordingFlights())
        s.known = SearchPhraseTests.mine
        s.text = "austin"
        s.suggestNow()
        let row = s.suggestions.items(.mine)[0]
        #expect(s.pick(row) == .openFlight(SearchPhraseTests.mine[1]))
        #expect(s.text == "austin")
        // A screen that opens none does not list them.
        #expect(SearchView.typingSuggestions(s.suggestions, results: [], opensKnown: false).items(.mine).isEmpty)
    }

    /// The summary row says the whole query; the rows under it only add to it.
    @Test func nothingIsOfferedTwice() {
        let s = Self.store(RecordingFlights())
        s.text = "cdg nce"; s.textChanged()
        #expect(s.intent.isComplete)
        #expect(!s.suggestions.items(.routes).isEmpty)
        #expect(SearchView.typingSuggestions(s.suggestions, results: [], intent: s.intent).items(.routes).isEmpty)
        s.text = "AF 84"; s.textChanged()
        #expect(SearchView.typingSuggestions(s.suggestions, results: [], intent: s.intent).items(.flights).isEmpty)
        #expect(!SearchView.sums(s.suggestions, s.intent))
        // Known with its route: that row says more than the summary, which goes.
        s.known = SearchPhraseTests.mine
        s.suggestNow()
        let shown = SearchView.typingSuggestions(s.suggestions, results: [], intent: s.intent)
        #expect(shown.items(.flights).count == 1)
        #expect(SearchView.sums(shown, s.intent))
    }

    /// Under the flights of a whole route, nothing guesses further: "AUS" is not the start of Austrian.
    @Test func aRouteFoundEndsTheGuessing() async {
        let s = Self.store(RecordingFlights { Self.board($0) })
        s.text = "SFO AUS"
        s.textChanged()
        #expect(!s.suggestions.items(.airlines).isEmpty)
        await s.search()
        #expect(!s.items.isEmpty)
        let shown = SearchView.typingSuggestions(s.suggestions, results: s.items, intent: s.intent)
        #expect(shown.all.allSatisfy { if case .mine = $0 { true } else { false } })
        // A city of several airports: the summary row says the route, once.
        s.text = "paris rome"
        s.textChanged()
        #expect(SearchView.typingSuggestions(s.suggestions, results: [], intent: s.intent).items(.routes).isEmpty)
    }

    /// The user's own flight in the results is not listed again under them; the same number another day is.
    @Test func anOwnFlightFoundIsListedOnce() {
        let out = R.at(1, 12), f = R.flight("AF84", "LFPG", "KSFO", out: out)
        let own = KnownFlight(id: UUID(), ident: "AF84", origin: "LFPG", destination: "KSFO", date: out.addingTimeInterval(600), followed: true)
        let old = KnownFlight(id: UUID(), ident: "AF84", origin: "LFPG", destination: "KSFO", date: out.addingTimeInterval(-86400 * 30), followed: false)
        let s = SearchSuggestions(groups: [.init(kind: .mine, items: [.mine(own), .mine(old)])])
        #expect(SearchView.typingSuggestions(s, results: [.live(f)]).all == [.mine(old)])
    }

    /// A place typed whole is that place: no other town whose name only starts the same.
    @Test func aWholeNameStopsAtItsWords() {
        let suggester = SearchSuggester.bundled()
        let bali = suggester.suggest("bali").items(.airports)
        #expect(bali.map(\.id) == ["airport:WADD", "board:WADD"])
        let porto = suggester.suggest("porto").items(.airports).map(\.id)
        #expect(porto.first == "airport:LPPR")
        #expect(porto.contains("airport:SBPA"))
    }

    /// A day being typed takes nothing away: the route stays summed up, and return searches it.
    @Test func aStartedDayKeepsTheWholeQuery() async {
        let flights = RecordingFlights { Self.board($0) }
        let s = Self.store(flights)
        s.liveDelay = .seconds(60)
        for text in ["paris rome", "paris rome d", "paris rome dem", "paris rome demain"] {
            s.text = text
            s.textChanged()
            #expect(s.whole?.isRoute == true, "\(text)")
            #expect(s.whole?.destinations == ["LIRF", "LIRA"], "\(text)")
        }
        s.text = "paris rome zzkq"; s.textChanged()
        #expect(s.whole == nil)
        s.text = "paris rome dem"; s.textChanged()
        #expect(s.submit() == .searching)
        #expect(s.text == "paris rome dem")
    }

    /// No flight on the route: its airports are one tap away, on the same day.
    @Test func aRouteWithoutFlightsOffersItsAirports() async {
        let s = Self.store(RecordingFlights())
        s.liveDelay = .seconds(60)
        s.text = "paris rome demain"
        await s.search()
        #expect(s.error == .notFound)
        #expect(s.suggestions.all.map(\.id) == ["airport:LFPG", "airport:LFPO", "airport:LIRF", "airport:LIRA"])
        s.pick(s.suggestions.all[2])
        #expect(s.intent.origins + s.intent.destinations == ["LIRF"])
        #expect(s.intent.day == LocalDay(year: 2026, month: 11, day: 2))
    }

    // MARK: A service that is down

    final class DownFlights: FlightService, Sendable {
        let error: APIError
        init(_ e: APIError) { error = e }
        func lookup(_ query: FlightQuery) async throws(APIError) -> [Flight] { throw error }
        func followed() async throws(APIError) -> [Flight] { [] }
        func follow(_ id: Flight.ID, notify: Bool) async throws(APIError) {}
        func unfollow(_ id: Flight.ID) async throws(APIError) {}
        func notifies(_ id: Flight.ID) async throws(APIError) -> Bool? { nil }
        func followDetails(_ id: Flight.ID) async throws(APIError) -> FollowDetails? { nil }
        func saveFollowDetails(_ id: Flight.ID, _ details: FollowDetails) async throws(APIError) {}
        func flight(_ id: Flight.ID) async throws(APIError) -> Flight { throw .notFound }
        func events(_ id: Flight.ID) async throws(APIError) -> [FlightEvent] { [] }
        func updates(for ids: [Flight.ID]) -> AsyncStream<Flight> { AsyncStream { $0.finish() } }
    }

    @Test(arguments: [APIError.providerUnavailable, .offline])
    func aNumberCanBeKeptWhenTheServiceIsDown(_ error: APIError) async {
        let s = Self.store(DownFlights(error))
        s.liveDelay = .seconds(60)
        s.text = "AF 84 demain"
        s.textChanged()
        #expect(s.keepable == nil)
        // The pause finds the service down: quiet, and the flight can be added all the same.
        await s.lookUpLive()
        #expect(s.error == nil)
        #expect(s.keepable == UpcomingFlight(ident: "AF84", day: LocalDay(year: 2026, month: 11, day: 2)))
        // With both airports typed, it carries them.
        s.text = "AF84 CDG SFO demain"
        s.textChanged()
        await s.search()
        #expect(s.error == error)
        #expect(s.keepable?.origin == "LFPG")
        #expect(s.keepable?.destination == "KSFO")
        // Nothing to keep without a number, or for yesterday.
        for text in ["CDG SFO demain", "AF84 hier"] {
            s.text = text
            s.textChanged()
            await s.search()
            #expect(s.keepable == nil, "\(text)")
        }
    }

    @Test func aNumberWeeksOutCanBeKeptWithoutSchedules() async {
        let s = Self.store(RecordingFlights(), nil)
        s.text = "AF84 22 nov"
        await s.search()
        #expect(s.note == SearchStore.unavailableNote)
        #expect(s.keepable?.id == "AF84 2026-11-22")
    }

    /// The flight to keep stands alone: no other row says its number again.
    @Test func theKeptFlightIsNotOfferedTwice() async {
        let s = Self.store(DownFlights(.providerUnavailable))
        s.known = SearchPhraseTests.mine
        s.text = "AF 84 demain"
        s.suggestNow()
        #expect(!s.suggestions.items(.flights).isEmpty)
        await s.search()
        let kept = s.keepable?.ident
        #expect(kept == "AF84")
        #expect(SearchView.typingSuggestions(s.suggestions, results: [], intent: s.intent, kept: kept).items(.flights).isEmpty)
    }

    /// "Not found" is an answer: the number may be wrong, so it is not kept.
    @Test func aNumberNobodyKnowsIsNotKept() async {
        let s = Self.store(RecordingFlights())
        s.text = "ZZ999"
        await s.search()
        #expect(s.error == .notFound)
        #expect(s.keepable == nil)
    }
}
