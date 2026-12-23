import FlightImportKit
import Foundation
import Observation

/// What picking a suggestion (or pressing return) asks of the screen.
public enum SearchPick: Equatable, Sendable {
    /// The field now holds the start of a query (an airline's or airport's code); keep the keyboard up.
    case filled
    /// The field holds a whole query and its search is running.
    case searching
    /// Open this airport's board (ICAO).
    case openAirport(String)
    /// Open this flight of the user's own.
    case openFlight(KnownFlight)
}

/// One row a search found: a tracked flight from today's lookups, or a flight on an airline's schedule
/// days or weeks ahead.
public enum SearchResult: Sendable, Hashable, Identifiable {
    case live(Flight), planned(ScheduledFlight)

    public var id: String {
        switch self {
        case .live(let f): "live \(f.id)"
        case .planned(let p): "planned \(p.id)"
        }
    }
    public var ident: String {
        switch self {
        case .live(let f): f.ident
        case .planned(let p): p.ident
        }
    }
    /// ICAO.
    public var origin: String {
        switch self {
        case .live(let f): f.originIcao
        case .planned(let p): p.origin
        }
    }
    /// ICAO.
    public var destination: String {
        switch self {
        case .live(let f): f.destinationIcao
        case .planned(let p): p.destination
        }
    }
    public var scheduledOut: Date? {
        switch self {
        case .live(let f): f.scheduledOut ?? f.estimatedOut
        case .planned(let p): p.scheduledOut
        }
    }

    /// True when it is the user's own flight `k`: its number, leaving the same day.
    func isSame(as k: KnownFlight) -> Bool {
        guard let out = scheduledOut, let date = k.date else { return false }
        return SearchText.ident(ident) == SearchText.ident(k.ident) && origin == k.origin && abs(out.timeIntervalSince(date)) < 12 * 3600
    }

    /// True when `airline` flies it, by its ICAO or IATA code, as operator or flight number prefix.
    func isFlown(by airline: Airline) -> Bool {
        let codes = Set([airline.id, airline.iata].compactMap { $0?.uppercased() })
        let carrier: String? = switch self {
        case .live(let f): f.operator
        case .planned(let p): p.airline
        }
        if let carrier, codes.contains(carrier.uppercased()) { return true }
        return codes.contains(SearchStore.airlinePrefix(ident.uppercased()))
    }
}

/// The lookups one intent costs, and how their rows are kept and ordered.
struct SearchRoute: Sendable {
    enum Grouping: Sendable { case byDestination, byOrigin }

    /// Same key, same lookups: the answer cache and the gate go by it. All the rest only keeps and orders
    /// the rows of an answer, so "Air France" typed after "Paris New York" narrows the list without a call.
    var key: String
    var live: [FlightQuery] = []
    var planned: [ScheduleQuery] = []
    /// Rows must leave from one of these (ICAO); empty keeps any.
    var origins: Set<String> = []
    var destinations: Set<String> = []
    var airline: Airline?
    /// For rows that carry neighbouring days (boards, route lookups, a flight number's schedules either
    /// side of midnight): the origin-local day asked for. Rows leaving on another day are dropped.
    var rowDay: LocalDay?
    var timeOfDay: Int?
    var timeRule: DateWords.TimeRule = .around
    var grouping: Grouping?
}

@MainActor @Observable
public final class SearchStore {
    public var text = ""
    public var date = Date.now
    /// What the search found, in the order the screen lists it.
    public private(set) var items: [SearchResult] = []
    /// The live rows of `items`.
    public var results: [Flight] { items.compactMap { if case .live(let f) = $0 { f } else { nil } } }
    /// What `text` reads as, updated on each change.
    public private(set) var intent = SearchIntent()
    /// A short line under the field when the search cannot look where the text asks.
    public private(set) var note: String?
    /// Why the search found nothing to show. A failed follow goes to `followError` instead (E6).
    public private(set) var error: APIError?
    /// Why the last follow from a result failed, with a retry that follows the same flight again (E6).
    public private(set) var followError: ActionFailure?
    /// Flights whose follow is on its way.
    public private(set) var following: Set<Flight.ID> = []
    public private(set) var isSearching = false
    /// Queries that found something, newest first, at most `recentLimit`.
    public private(set) var recent: [String] = []
    /// What the field offers for `text`, worked out with each change (`textChanged()`).
    public private(set) var suggestions: SearchSuggestions = .empty
    /// The followed and past flights suggestions come from; the screen sets them.
    public var known: [KnownFlight] = [] {
        didSet { if known != oldValue { indexKnown() } }
    }
    /// The airlines a long list can be narrowed to, the most flights first; empty when the text names one.
    public private(set) var airlineChoices: [Airline] = []
    /// True when the last lookup for this text met a service that is down, absent or out of reach.
    private(set) var isDown = false

    public static let recentLimit = 6
    /// Schedules this build has no service for.
    public static let unavailableNote = "Future dates need the live service"
    /// The schedules service refused (its spend cap, an outage).
    public static let schedulesDownNote = "Schedules are unavailable right now"
    /// The backend stopped at its page limit: a busy airport's day holds more.
    public static let truncatedNote = "Showing the first flights. Add a destination for more."
    /// Nothing leaves after, or before, the time typed: the list shows the closest flights instead.
    public static let closestNote = "No flight at that time. These are the closest."
    public static let beyondReachNote = "Airline schedules only go \(DateWords.maxDaysAhead) days ahead"
    nonisolated static let recentKey = "recentSearches"

    private let flights: any FlightService
    private let schedules: any ScheduleService
    /// The device calendar dates are typed in.
    @ObservationIgnored var timeZone: TimeZone = .current
    /// A bare "3 4" reads month first (the US way).
    @ObservationIgnored var monthFirst = Locale.current.region == .unitedStates
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let suggester: SearchSuggester
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var searchGeneration = 0
    @ObservationIgnored private(set) var gate = LiveLookupGate()
    /// The most calls one search fans out to over a city's airports.
    nonisolated static let maxCalls = 4
    /// What a route's lookups answered: rows before filters and order, the error when none answered.
    struct Answer: Sendable {
        var rows: [SearchResult] = []
        var error: APIError?
        var note: String?
        /// The service is down, absent from this build, or out of reach.
        var isDown = false
    }
    /// The latest answers by route key, for `keepFor`: shown at once when the text comes back to them.
    @ObservationIgnored private var answers: [String: (answer: Answer, at: Date)] = [:]
    /// Ten minutes: older rows would show delays and gates that have moved on.
    nonisolated static let keepFor: TimeInterval = 600
    /// `known`, indexed off the main thread.
    @ObservationIgnored private var knownIndex = KnownFlights.empty
    @ObservationIgnored private var indexTask: Task<Void, Never>?
    /// The day and time words of the text: a picked suggestion replaces the rest and keeps these.
    @ObservationIgnored private var when = ""
    @ObservationIgnored private var zones: [String: TimeZone] = [:]
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    /// The route the running `search()` asks, so a change of text to another route drops it (D1).
    @ObservationIgnored private var searchingKey: String?
    /// The answer `items` come from, so a change of text narrows it, or drops the rows that no longer fit.
    @ObservationIgnored private var shown: (key: String, answer: Answer)?
    /// The text `textChanged()` last handled.
    @ObservationIgnored private var handledText: String?

    /// The pause in typing before a complete flight number or route is looked up.
    @ObservationIgnored var liveDelay: Duration = .milliseconds(250)

    /// - Parameters:
    ///   - defaults: where recent searches persist; nil keeps them in memory only.
    ///   - suggester: the airports and airlines suggestions come from (the bundled lists).
    ///   - schedules: airline schedules, for days past the reach of today's lookups.
    public init(flights: any FlightService, schedules: any ScheduleService = UnavailableScheduleService(),
                defaults: UserDefaults? = nil, suggester: SearchSuggester = .bundled(),
                now: @escaping @Sendable () -> Date = { .now }) {
        self.flights = flights
        self.schedules = schedules
        self.defaults = defaults
        self.suggester = suggester
        self.now = now
        recent = defaults?.stringArray(forKey: Self.recentKey) ?? []
    }

    // MARK: Typing

    /// The screen calls this on every change of `text`: suggestions follow at once, and a complete flight
    /// number or route is looked up after `liveDelay` without a further change.
    public func textChanged() {
        // The field's change handler repeats a change `pick` already made: nothing new to do.
        guard text != handledText else { return }
        handledText = text
        liveTask?.cancel()
        let typed = text
        intent = readIntent()
        let route = currentRoute()
        // A search sent for another route (return, then more typing that starts no search of its own):
        // its answer must never land under the new text (D1).
        if let key = searchingKey, route?.key != key {
            searchTask?.cancel()
            searchTask = nil
            searchingKey = nil
            searchGeneration += 1
            isSearching = false
        }
        if let route, let shown, shown.key == route.key {
            list(shown.answer, route)
        } else if let route, let kept = kept(route.key), kept.error == nil, !rows(kept, route).isEmpty {
            // Answered a few minutes ago: there at once, and the pause below refreshes it.
            error = nil; isDown = false
            show(kept, route)
        } else {
            clearRows()
            error = nil; note = nil; isDown = false
        }
        if intent.isBeyondReach { note = Self.beyondReachNote } else if note == Self.beyondReachNote { note = nil }
        refreshSuggestions()
        if typed.trimmingCharacters(in: .whitespaces).isEmpty {
            isSearching = false
            return
        }
        let liveDelay = liveDelay
        liveTask = Task { [weak self] in
            try? await Task.sleep(for: liveDelay)
            guard !Task.isCancelled, let self, self.text == typed else { return }
            await self.lookUpLive()
        }
    }

    /// Recomputes `suggestions` for `text` as it stands (return, tests).
    public func suggestNow() {
        if indexTask != nil {
            indexTask?.cancel()
            indexTask = nil
            knownIndex = KnownFlights(known, suggester: suggester)
        }
        intent = readIntent()
        refreshSuggestions()
    }

    /// Suggestions for the text without its day and time, which name nothing to look for.
    private func refreshSuggestions() {
        let (rest, when) = intent.splittingWhen(text)
        self.when = when
        // "CDG ": the space says the airport is typed and what follows is where to.
        let typed = text.last?.isWhitespace == true && !rest.isEmpty ? rest + " " : rest
        var found = suggester.suggest(typed, index: knownIndex, recent: recent)
        if found.isEmpty, let shorter = Self.withoutStartedDate(typed) {
            found = suggester.suggest(shorter, index: knownIndex, recent: recent)
        }
        // A board opens on today's flights: not what "CDG tomorrow" asks.
        if intent.day != nil { found = found.filter { if case .board = $0 { false } else { true } } }
        if found != suggestions { suggestions = found }
    }

    /// The whole query the text makes, a day still being typed left aside ("paris rome dem"); nil when a
    /// piece is missing or a word was not read.
    var whole: SearchIntent? {
        if intent.isComplete { return intent }
        guard !intent.leftover.isEmpty, let shorter = Self.withoutStartedDate(text) else { return nil }
        let i = self.intent(for: shorter)
        return i.isComplete ? i : nil
    }

    /// "paris rome dem" without the day it starts to say; nil when the last word starts none.
    nonisolated static func withoutStartedDate(_ text: String) -> String? {
        guard let cut = text.lastIndex(where: \.isWhitespace), cut != text.index(before: text.endIndex),
              DateWords.isStart(ofDateWord: SearchText.fold(String(text[cut...]))) else { return nil }
        return String(text[..<cut])
    }

    /// Indexes `known` off the main thread, then refreshes what is suggested for the text on screen.
    private func indexKnown() {
        indexTask?.cancel()
        let known = known, suggester = suggester
        indexTask = Task { [weak self] in
            let index = await Task.detached(priority: .userInitiated) { KnownFlights(known, suggester: suggester) }.value
            guard !Task.isCancelled, let self else { return }
            self.indexTask = nil
            self.knownIndex = index
            if !self.text.isEmpty { self.refreshSuggestions() }
        }
    }

    /// The query a pause may look up now, if any.
    func liveQuery() -> FlightQuery? { suggester.liveQuery(text, date: date) }

    /// The query return searches: the text as parsed, else a route named by cities.
    func currentQuery() -> FlightQuery? { FlightQuery.parse(text, date: date) ?? liveQuery() }

    /// What `text` reads as now.
    func readIntent() -> SearchIntent {
        SearchIntent.parse(text, now: now(), tz: timeZone, monthFirst: monthFirst, suggester: suggester)
    }

    /// The lookups for `intent`, else for the text as `currentQuery` reads it; nil when there is nothing
    /// to look up or the date is past the schedules' reach.
    func currentRoute() -> SearchRoute? {
        guard !intent.isBeyondReach else { return nil }
        if let r = route(for: intent) { return r }
        guard !intent.isSearchable, let q = currentQuery() else { return nil }
        return SearchRoute(key: LiveLookupGate.key(q), live: [q])
    }

    /// Today's live paths when the origin-local day is today, tomorrow or the day after (the reach of
    /// `flight-lookup`), airline schedules further ahead. An airline alone has no lookup.
    func route(for i: SearchIntent) -> SearchRoute? {
        guard i.isSearchable else { return nil }
        let today = LocalDay(now(), in: i.origins.first.map(zone) ?? timeZone)
        let day = i.day ?? today
        let near = today.days(to: day) <= 2
        // The origin-local day on every path, typed or not: the board shortcut, the lookup's date and
        // `rowDay` must agree (a phone in Los Angeles at 16:00 is already tomorrow in Paris).
        let when = noon(day)
        var r = SearchRoute(key: "", origins: Set(i.origins), destinations: Set(i.destinations),
                            airline: i.airline, timeOfDay: i.timeOfDay, timeRule: i.timeRule)
        if let ident = i.ident {
            r.airline = nil
            if near {
                r.live = [.ident(ident, date: when)]
            } else {
                r.planned = [ScheduleQuery(ident: designator(ident, i.airline), day: day)]
                r.rowDay = day
            }
        } else if !i.origins.isEmpty, !i.destinations.isEmpty {
            let pairs = Self.pairs(i.origins, i.destinations)
            // A route lists the day closest to the time first, so it asks the whole day.
            if near {
                r.live = pairs.map { .route(origin: $0.0, destination: $0.1, date: when) }
            } else {
                r.planned = pairs.map { ScheduleQuery(origin: $0.0, destination: $0.1, airline: i.airline?.id, day: day) }
            }
            r.rowDay = day
        } else if !i.origins.isEmpty || !i.destinations.isEmpty {
            let fromOrigin = !i.origins.isEmpty
            let places = Array(Self.largestFirst(fromOrigin ? i.origins : i.destinations).prefix(Self.maxCalls))
            r.grouping = fromOrigin ? .byDestination : .byOrigin
            if near {
                r.live = places.map { .airport($0) }
                r.rowDay = i.day
            } else {
                // A whole day at a hub can pass the backend's page limit: the hours around the time asked.
                r.planned = places.map {
                    fromOrigin ? ScheduleQuery(origin: $0, airline: i.airline?.id, day: day, time: i.timeOfDay)
                               : ScheduleQuery(destination: $0, airline: i.airline?.id, day: day, time: i.timeOfDay)
                }
                // The backend reads a destination-only query on the destination's day: holding its rows
                // to their origin's day would drop most of them.
                if fromOrigin { r.rowDay = day }
            }
        } else {
            return nil
        }
        let calls = r.live.map { LiveLookupGate.key($0, calendar: calendar) }
            + r.planned.map {
                "plan:\($0.origin ?? "")-\($0.destination ?? "")-\($0.airline ?? "")-\($0.ident ?? "")-\($0.day)-\($0.time.map(String.init) ?? "")"
            }
        r.key = calls.joined(separator: "|")
        return r
    }

    nonisolated private static func sizeRank(_ icao: String) -> Int {
        switch AirportSizes.bundled.size(icao) { case .large: 0; case .medium: 1; case .small: 2 }
    }

    /// Airports by size, large first, in their own order within a size.
    nonisolated static func largestFirst(_ codes: [String]) -> [String] {
        codes.enumerated().sorted { (sizeRank($0.element), $0.offset) < (sizeRank($1.element), $1.offset) }.map(\.element)
    }

    /// The origin to destination pairs a two-place search asks, at most `maxCalls`: the largest
    /// airports first, spread over both ends (the first two of each before a third of either), an
    /// origin's turn before a destination's.
    nonisolated static func pairs(_ origins: [String], _ destinations: [String]) -> [(String, String)] {
        let from = largestFirst(origins), to = largestFirst(destinations)
        var all: [(key: (Int, Int, Int, Int), pair: (String, String))] = []
        for (i, o) in from.enumerated() {
            for (j, d) in to.enumerated() where d != o {
                all.append(((sizeRank(o) + sizeRank(d), max(i, j), i, j), (o, d)))
            }
        }
        return all.sorted { $0.key < $1.key }.prefix(maxCalls).map(\.pair)
    }

    /// The calls `r` costs against the gate; schedules this build cannot reach throw before any network.
    func cost(_ r: SearchRoute) -> Int {
        r.live.count + (schedules is UnavailableScheduleService ? 0 : r.planned.count)
    }

    /// The airport's time zone, else the device's.
    private func zone(_ icao: String) -> TimeZone {
        if let z = zones[icao] { return z }
        let z = suggester.airport(code: icao).flatMap { TimeZone(identifier: $0.tz) } ?? timeZone
        zones[icao] = z
        return z
    }

    /// The day and the minute of `date` on the clocks of `icao`.
    private func local(_ date: Date, at icao: String) -> (day: LocalDay, minutes: Int) {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down)) + zone(icao).secondsFromGMT(for: date)
        let days = Int((Double(seconds) / 86_400).rounded(.down))
        return (DateWords.add(days, to: LocalDay(year: 1970, month: 1, day: 1)), (seconds - days * 86_400) / 60)
    }

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }

    /// Noon of `day` on the device calendar: the date a lookup reads that day from.
    private func noon(_ day: LocalDay) -> Date {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? date
    }

    /// The airline code a flight number starts with: three letters when its third character is a
    /// letter ("AFR84"), else two ("AF84", "U21234").
    nonisolated static func airlinePrefix(_ ident: String) -> String {
        let chars = Array(ident)
        guard chars.count > 2 else { return ident }
        return String(chars[..<(chars[2].isLetter ? 3 : 2)])
    }

    /// The IATA designator schedules want ("AF84" for "AFR84"); the ident as typed when no IATA code is known.
    func designator(_ ident: String, _ airline: Airline?) -> String {
        let code = Self.airlinePrefix(ident)
        guard code.count == 3, let iata = (suggester.airline(code: code) ?? airline)?.iata else { return ident }
        return iata + ident.dropFirst(3)
    }

    /// Every lookup of `r` at once. Not found counts as no rows; the first other error stands only when no
    /// lookup answered. Schedules the build cannot reach, or that refuse, give a note instead, and so does
    /// an answer cut at the backend's page limit.
    func fetch(_ r: SearchRoute) async -> Answer {
        let flights = self.flights, schedules = self.schedules
        let live = await withTaskGroup(of: (Int, Result<[Flight], APIError>).self) { g in
            for (k, q) in r.live.enumerated() {
                g.addTask {
                    do throws(APIError) { return (k, .success(try await flights.lookup(q))) } catch { return (k, .failure(error)) }
                }
            }
            var out: [(Int, Result<[Flight], APIError>)] = []
            for await x in g { out.append(x) }
            return out.sorted { $0.0 < $1.0 }.map { $0.1.map { $0.map(SearchResult.live) } }
        }
        let planned = await withTaskGroup(of: (Int, Result<ScheduleDay, APIError>).self) { g in
            for (k, q) in r.planned.enumerated() {
                g.addTask {
                    do throws(APIError) { return (k, .success(try await schedules.scheduleDay(q))) } catch { return (k, .failure(error)) }
                }
            }
            var out: [(Int, Result<ScheduleDay, APIError>)] = []
            for await x in g { out.append(x) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
        let builtIn = !(schedules is UnavailableScheduleService)
        var answer = Answer()
        var answered = false, firstError: APIError?
        let truncated = planned.contains { (try? $0.get())?.truncated == true }
        for result in live + planned.map({ $0.map { $0.flights.map(SearchResult.planned) } }) {
            switch result {
            case .success(let rows): answered = true; answer.rows += rows
            case .failure(.notFound): answered = true
            case .failure(.providerUnavailable) where !r.planned.isEmpty:
                answer.note = builtIn ? Self.schedulesDownNote : Self.unavailableNote
                answer.isDown = true
            case .failure(let e): firstError = firstError ?? e
            }
        }
        if truncated, answer.note == nil { answer.note = Self.truncatedNote }
        if !answered, answer.note == nil {
            answer.error = firstError ?? .notFound
            answer.isDown = firstError == .providerUnavailable || firstError == .offline
        }
        return answer
    }

    /// The rows of `answer` that fit `r`, once each, in the order the screen lists them.
    func rows(_ answer: Answer, _ r: SearchRoute) -> [SearchResult] {
        var seen: Set<String> = []
        var kept: [Row] = []
        for row in answer.rows where seen.insert(row.id).inserted {
            if !r.origins.isEmpty, !r.origins.contains(row.origin) { continue }
            if !r.destinations.isEmpty, !r.destinations.contains(row.destination) { continue }
            if let a = r.airline, !row.isFlown(by: a) { continue }
            let out = row.scheduledOut
            let clock = out.map { local($0, at: row.origin) }
            if let d = r.rowDay, let clock, clock.day != d { continue }
            kept.append(Row(result: row, out: out ?? .distantFuture, minutes: clock?.minutes))
        }
        if let t = r.timeOfDay {
            // "after 18h" keeps what leaves later; when nothing does, the closest flights stay.
            let fit = kept.filter { Self.fits($0.minutes, r) }
            if !fit.isEmpty { kept = fit }
            for i in kept.indices {
                let d = abs((kept[i].minutes ?? t) - t)
                kept[i].distance = min(d, 1440 - d)
            }
        }
        return ordered(kept, r).map(\.result)
    }

    /// True when a departure, in minutes after midnight, respects the time typed; one without a time does.
    private static func fits(_ minutes: Int?, _ r: SearchRoute) -> Bool {
        guard let m = minutes, let t = r.timeOfDay else { return true }
        return switch r.timeRule { case .after: m >= t; case .before: m <= t; case .around: true }
    }

    private struct Row {
        var result: SearchResult
        var out: Date
        /// After midnight, at the origin.
        var minutes: Int?
        /// From the time of day asked for.
        var distance = 0
    }

    /// By departure, or by distance to the time of day asked for. A one-place search groups rows by
    /// their other end, the ends the traveller already knows first, then by earliest departure.
    private func ordered(_ rows: [Row], _ r: SearchRoute) -> [Row] {
        func before(_ a: Row, _ b: Row) -> Bool {
            (a.distance, a.out, a.result.ident) < (b.distance, b.out, b.result.ident)
        }
        guard let grouping = r.grouping else { return rows.sorted(by: before) }
        let end: (Row) -> String = grouping == .byDestination ? { $0.result.destination } : { $0.result.origin }
        let knownEnds = Set(known.map { grouping == .byDestination ? $0.destination : $0.origin })
        let groups = Dictionary(grouping: rows, by: end).map { g in
            (rank: (knownEnds.contains(g.key) ? 0 : 1, g.value.map(\.out).min() ?? .distantFuture, g.key), rows: g.value.sorted(by: before))
        }
        return groups.sorted { $0.rank < $1.rank }.flatMap(\.rows)
    }

    /// Lists `answer` as `r` keeps and orders it, with its note, or the one that says the time typed was missed.
    private func list(_ answer: Answer, _ r: SearchRoute) {
        let new = rows(answer, r)
        if new != items { items = new }
        let missed = new.first.map { row in !Self.fits(row.scheduledOut.map { local($0, at: row.origin).minutes }, r) } ?? false
        note = answer.note ?? (missed ? Self.closestNote : nil)
        airlineChoices = r.airline == nil ? Self.choices(new, suggester) : []
    }

    /// Shows `answer` for `r`.
    private func show(_ answer: Answer, _ r: SearchRoute) {
        list(answer, r)
        shown = (r.key, answer)
    }

    private func clearRows() {
        if !items.isEmpty { items = [] }
        airlineChoices = []
        shown = nil
    }

    /// The answer of the last `keepFor` seconds.
    private func kept(_ key: String) -> Answer? {
        answers[key].flatMap { now().timeIntervalSince($0.at) < Self.keepFor ? $0.answer : nil }
    }

    /// The three airlines with the most of `rows`, when there are enough rows and airlines to choose from.
    nonisolated static func choices(_ rows: [SearchResult], _ suggester: SearchSuggester) -> [Airline] {
        guard rows.count >= 8 else { return [] }
        var counts: [String: (airline: Airline, count: Int)] = [:]
        for row in rows {
            guard let a = suggester.airline(code: airlinePrefix(row.ident.uppercased())) else { continue }
            counts[a.id, default: (a, 0)].count += 1
        }
        guard counts.count > 1 else { return [] }
        return counts.values.sorted { ($1.count, $0.airline.name) < ($0.count, $1.airline.name) }.prefix(3).map(\.airline)
    }

    /// The flight number typed, to keep on this device and follow once the lookup answers again: offered
    /// when the service is down. nil without a number, or for a day gone by.
    public var keepable: UpcomingFlight? {
        guard isDown, let ident = intent.ident else { return nil }
        let today = LocalDay(now(), in: timeZone), day = intent.day ?? today
        guard today.days(to: day) >= 0 else { return nil }
        func only(_ codes: [String]) -> String? { codes.count == 1 ? codes[0] : nil }
        return UpcomingFlight(ident: ident, day: day, origin: only(intent.origins), destination: only(intent.destinations))
    }

    /// The lookups for what is typed, when the gate allows them: a whole flight number in any form the
    /// intent reads ("84 af", "air france 84"), a route both of whose ends are typed in full ("paris
    /// marseille"), an airline at an airport, or a sentence with a day. A half-typed place ("Paris to San F",
    /// "paris nan") waits. A later change of text cancels them and drops their answer. Errors stay quiet
    /// while typing (return shows them), but a limit stops live lookups for a while.
    func lookUpLive() async {
        intent = readIntent()
        let named = intent.leftover.isEmpty && (intent.isRoute || intent.airline != nil && !(intent.origins + intent.destinations).isEmpty)
        guard liveQuery() != nil || intent.ident != nil || named || (intent.day != nil && intent.isSearchable),
              !suggester.mayGrow(text), let r = currentRoute() else { return }
        let cost = cost(r)
        switch gate.verdict(for: r.key, cost: cost, now: now()) {
        case .wait: return
        case .reuse:
            // Asked a moment ago (the text went back to it): the answer then, no second call.
            if shown?.key != r.key, let a = kept(r.key) {
                show(a, r)
                if items.isEmpty, note == nil { shown = nil }
            }
            return
        case .send: break
        }
        gate.didSend(now: now(), cost: cost)
        searchGeneration += 1
        let gen = searchGeneration
        isSearching = true
        let a = await fetch(r)
        guard gen == searchGeneration, !Task.isCancelled else {
            // Dropped because the text moved on, with no newer lookup to end the spinner in its place.
            if gen == searchGeneration { isSearching = false }
            return
        }
        isDown = a.isDown
        if let e = a.error {
            if e == .rateLimited || e == .planLimit { gate.didHitLimit(now: now()) }
            if e == .notFound { answer(r.key, a) }
            // Rows answered a few minutes ago stay under a refresh that failed.
            if e == .notFound || shown?.key != r.key { clearRows() }
        } else {
            show(a, r); error = nil
            answer(r.key, a)
        }
        isSearching = false
    }

    // MARK: Picking

    /// The row the user tapped: the field takes its text, the day and time typed stay, and a whole query
    /// (a flight number, a route, a recent search) runs at once.
    @discardableResult
    public func pick(_ s: SearchSuggestion) -> SearchPick {
        switch s {
        case .board(let a): return .openAirport(a.id)
        case .mine(let k): return .openFlight(k)
        default: break
        }
        guard let picked = suggestions.text(picking: s) else { return .filled }
        if case .recent = s { text = picked } else if when.isEmpty { text = picked } else {
            // A code waits for its number or its other end: the day goes before it, not in between.
            text = s.searches ? "\(picked) \(when)" : "\(when) \(picked)"
        }
        textChanged()
        guard s.searches else { return .filled }
        run()
        return .searching
    }

    /// Return: a whole query as typed, else the top suggestion when there is one, else the text as typed.
    @discardableResult
    public func submit() -> SearchPick {
        suggestNow()
        // A whole query ("paris nyc next week") runs as typed: a suggestion would replace it.
        if whole == nil, let top = suggestions.top { return pick(top) }
        run()
        return .searching
    }

    private func run() {
        liveTask?.cancel()
        searchTask?.cancel()
        searchTask = Task { [weak self] in await self?.search() }
    }

    /// Adds `airline` to the text as if typed: the list narrows to its flights.
    public func narrow(to airline: Airline) {
        text = SearchStart.appending(airline.name, to: text)
        textChanged()
    }

    // MARK: Search

    /// On any error `text` stays as typed. The latest call wins; a superseded call drops its result.
    public func search() async {
        liveTask?.cancel()
        searchGeneration += 1
        let gen = searchGeneration
        intent = readIntent()
        guard let r = currentRoute() else {
            clearRows(); isSearching = false; isDown = false
            if intent.isBeyondReach { note = Self.beyondReachNote; error = nil } else { note = nil; error = .notFound }
            return
        }
        isSearching = true
        searchingKey = r.key
        let typed = text
        let a = await fetch(r)
        guard gen == searchGeneration else { return }
        searchingKey = nil
        // The text changed while the answer was on its way: keep it only if it still reads as this route.
        if text != typed {
            intent = readIntent()
            guard currentRoute()?.key == r.key else { isSearching = false; return }
        }
        isDown = a.isDown
        if let e = a.error {
            error = e
            if e == .rateLimited { gate.didHitLimit(now: now()) }
            if e == .notFound { clearRows(); note = nil; answer(r.key, a) }
        } else {
            show(a, r)
            answer(r.key, a)
            error = items.isEmpty && note == nil ? .notFound : nil
            if !items.isEmpty { remember(text) }
        }
        if error == .notFound, intent.isRoute { (suggestions, when) = (ends(intent), intent.splittingWhen(text).when) }
        isSearching = false
    }

    /// The airports of a route no flight was found on, two at each end: a pick leads to all of one's
    /// flights, on the day typed.
    private func ends(_ i: SearchIntent) -> SearchSuggestions {
        let codes = i.origins.prefix(2) + i.destinations.prefix(2)
        return SearchSuggestions(groups: [.init(kind: .airports, items: codes.compactMap(suggester.airport(code:)).map { .airport($0) })])
    }

    /// Keeps an answer for the gate's reuse window, and to show again for `keepFor`.
    private func answer(_ key: String, _ a: Answer) {
        let at = now()
        gate.didAnswer(key, now: at)
        answers = answers.filter { at.timeIntervalSince($0.value.at) < Self.keepFor }
        answers[key] = (a, at)
    }

    /// True when the flight is now followed. A failure (plan and rate limits included) sets `followError`,
    /// never the search's `error`, so its Retry follows again instead of searching again (E6). A second
    /// call while the first is on its way returns false and sends nothing.
    public func follow(_ flight: Flight) async -> Bool {
        guard following.insert(flight.id).inserted else { return false }
        defer { following.remove(flight.id) }
        do {
            try await flights.follow(flight.id, notify: true)
            followError = nil
            return true
        } catch {
            followError = ActionFailure(.follow, error) { [weak self] in _ = await self?.follow(flight) }
            return false
        }
    }

    public func clearFollowError() { followError = nil }

    public func clearRecent() {
        recent = []
        defaults?.removeObject(forKey: Self.recentKey)
    }

    #if DEBUG
    /// Replaces the recent list without persisting it (previews and snapshots).
    func seedRecent(_ queries: [String]) {
        recent = Array(queries.prefix(Self.recentLimit))
    }
    #endif

    /// What `query` reads as now (a recent search's description).
    func intent(for query: String) -> SearchIntent {
        SearchIntent.parse(query, now: now(), tz: timeZone, monthFirst: monthFirst, suggester: suggester)
    }

    /// Trimmed and as typed, moved to the front, deduplicated whatever the case, capped.
    private func remember(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        recent = Array(([q] + recent.filter { $0.caseInsensitiveCompare(q) != .orderedSame }).prefix(Self.recentLimit))
        defaults?.set(recent, forKey: Self.recentKey)
    }
}
