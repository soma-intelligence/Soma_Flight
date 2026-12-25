import Foundation
import Observation
import FlightCore

@MainActor @Observable
public final class PassportStore {
    /// nil = all time. Changing it recomputes every figure.
    public var year: Int? {
        didSet { if year != oldValue { recompute() } }
    }
    public private(set) var error: APIError?
    public private(set) var isOffline = false
    /// Save time of the cached history while offline, nil when the data is live.
    public private(set) var lastUpdated: Date?
    /// True once a `load()` has finished, whatever its outcome (see `MyFlightsStore.hasLoaded`).
    public private(set) var hasLoaded = false
    /// When the history was last confirmed: now after a successful load, the cache's save time while offline.
    public internal(set) var fetchedAt: Date?
    /// The device holds a saved history for this account (maybe empty): the screen shows it, not a loader.
    public private(set) var hasCache = false

    /// The tab's totals for the chosen year (core `computePassport`).
    public private(set) var stats: PassportStats = .empty
    /// The full Passport figures for the chosen year (core `computePassportDetail`).
    public private(set) var detail: PassportDetail = .empty
    /// The aircraft figures for the chosen year (core `computeAircraftStats`).
    public private(set) var aircraft: AircraftStats = .empty
    /// The Delay Report for the chosen year (`DelayReport`, airlines as ICAO codes).
    public private(set) var delayReport: DelayReport = .empty
    /// Goes up every time the figures are recomputed; what a rendered copy (the share image) keys on.
    public private(set) var revision = 0

    private var all: [PastFlight] = [] {
        // A refresh that brings back the same history leaves every figure as it is.
        didSet { if all != oldValue { remap() } }
    }
    /// Followed flights that are over but not archived yet (`showLanded`), shown until the history has
    /// their archived row. Never saved to the device's copy.
    private var landed: [PastFlight] = [] {
        didSet { if landed != oldValue { remap() } }
    }
    /// Flights deleted with an Undo still on offer (`HomeModel.deletePastFlightWithUndo`): out of every list
    /// and figure, but still on the server until the Undo window is over.
    public private(set) var hidden: Set<PastFlight.ID> = [] {
        didSet { if hidden != oldValue { remap() } }
    }
    /// The history plus the landed flights it does not hold yet, less the hidden ones.
    private var rows: [PastFlight] {
        let shown = landed.isEmpty ? all : all + landed.filter { l in !all.contains { LandedFlights.same($0, l) } }
        return hidden.isEmpty ? shown : shown.filter { !hidden.contains($0.id) }
    }

    /// Takes a flight out of the lists and figures while its delete waits out the Undo window.
    public func hide(_ id: PastFlight.ID) { hidden.insert(id) }

    /// Puts a hidden flight back (Undo, or the server refused the delete).
    public func unhide(_ id: PastFlight.ID) { hidden.remove(id) }

    /// The flight with this id, hidden ones included.
    public func flight(_ id: PastFlight.ID) -> PastFlight? { all.first { $0.id == id } }
    /// `all` as the core reads it: airlines as ICAO codes, countries filled from the airports.
    private var mapped: [PastFlight] = []
    private var core: [FlightCore.PastFlight] = []
    private var facts: [AircraftFact] = [] {
        didSet { if facts != oldValue { figures = [:] } }
    }
    /// The figures already worked out, by year (nil: all time): going back to a year shows them at once.
    @ObservationIgnored private var figures: [Int?: Figures] = [:]
    /// The Schengen count of the last day asked for; the card asks on every render.
    @ObservationIgnored private var schengenAnswer: (day: Schengen.Day, summary: Schengen.Summary?)?
    /// The memory of the last day asked for, like `schengenAnswer`.
    @ObservationIgnored private var weekAnswer: (day: Schengen.Day, flight: PastFlight?)?
    /// The registrations `facts` was asked for, so a reload with the same tails does not ask again.
    private var factsAskedFor: [String]?

    private let history: any HistoryService
    private let cache: (any PastFlightCache)?
    private let reference: ReferenceData
    private let factsService: (any AircraftFactsService)?
    private let airport: @Sendable (String) -> Airport?
    private let asOf: Date
    private let countries: [FlightCore.CountryInfo]
    private let types: [FlightCore.TypeInfo]
    /// The account's travel journal: a deleted flight's photos go with it. Nil keeps no photos.
    private let journal: (any TravelJournal)?
    /// The account this history belongs to (nil: nobody, or the fakes). What else is kept per account on
    /// the device, like the status goals, follows it.
    public let owner: UUID?

    /// - Parameters:
    ///   - reference: airlines (names mapped to ICAO), aircraft types and countries.
    ///   - facts: airframe delivery dates for ages; nil means none, and the ages hide.
    ///   - asOf: the day ages are counted to.
    ///   - airports: where a flight's country comes from when the flight does not carry it.
    ///   - journal: the account's travel journal, whose photos of a flight are deleted with the flight.
    ///   - owner: the account the history belongs to.
    public init(history: any HistoryService, cache: (any PastFlightCache)? = nil, reference: ReferenceData = .bundled(),
                facts: (any AircraftFactsService)? = nil, asOf: Date = Date.now,
                airports: (@Sendable (String) -> Airport?)? = nil, journal: (any TravelJournal)? = nil,
                owner: UUID? = nil) {
        self.history = history; self.cache = cache; self.reference = reference; self.journal = journal
        self.owner = owner
        self.factsService = facts; self.asOf = asOf
        self.airport = airports ?? Self.bundledAirports
        countries = reference.countries.map(\.coreInfo)
        types = reference.types.map(\.coreTypeInfo)
    }

    /// The bundled airport directory, read once for every store that is not handed one.
    nonisolated static let bundledAirports: @Sendable (String) -> Airport? = AirportDirectory.bundled().lookup

    /// Flights as the core reads them: the airline as its ICAO code when the reference list knows the
    /// name or code (else as given), the countries from the airports when the flight does not carry them.
    nonisolated static func mapped(_ flights: [PastFlight], reference: ReferenceData,
                                   airport: (String) -> Airport?) -> [PastFlight] {
        flights.map { f in
            var m = f
            if let name = f.airline, let hit = reference.airline(name) { m.airline = hit.id }
            m.originCountry = f.originCountry ?? airport(f.originIcao)?.country
            m.destinationCountry = f.destinationCountry ?? airport(f.destinationIcao)?.country
            return m
        }
    }

    /// Flights in the selected year (by local departure date), newest first. Kept by `recompute`, like
    /// `years`: the Passport tab reads both on every render, and filtering and sorting the whole history
    /// each time grew with it.
    public private(set) var flights: [PastFlight] = []
    /// Every flight of the history, whatever the year (airlines as the core reads them, ICAO when known).
    public var allFlights: [PastFlight] { mapped }
    /// Years with at least one flight, newest first.
    public private(set) var years: [Int] = []
    /// `mapped` cut to the selected year, for the liveries (`topAirline`).
    private var mappedInYear: [PastFlight] = []

    /// CO2 for one passenger over the selected year's flights (`FlightEmissions`, economy when the class is
    /// not noted), and how many flights it counts (canceled and private ones add nothing).
    public private(set) var emissions: (kilograms: Double, flights: Int) = (0, 0)
    /// The chosen year's private flights and their time.
    public private(set) var privateFlights = PrivateFlights(count: 0, minutes: 0)

    /// The Schengen 90/180 count on `now`'s date (in `zone`) over the whole history, whatever the year; nil
    /// when the history never shows the traveller in the area.
    public func schengen(on now: Date, in zone: TimeZone = .current) -> Schengen.Summary? {
        let day = Schengen.Day(now, in: zone)
        _ = revision // the count follows the history: whoever reads it is told when the figures change
        if let held = schengenAnswer, held.day == day { return held.summary }
        let summary = Schengen.summary(mapped, on: day, airport: airport)
        schengenAnswer = (day, summary)
        return summary
    }

    /// The flight of this week in an earlier year (`PassportMemories.thisWeek`), whatever the year chosen.
    public func thisWeek(on now: Date, in zone: TimeZone = .current) -> PastFlight? {
        let day = Schengen.Day(now, in: zone)
        _ = revision
        if let held = weekAnswer, held.day == day { return held.flight }
        let flight = PassportMemories.thisWeek(rows, now: now, zone: zone)
        weekAnswer = (day, flight)
        return flight
    }

    /// The selected year's flights with journal photos, newest first, each with its first photo.
    public func covers(limit: Int = 20) async -> [JournalCover] {
        guard let journal else { return [] }
        let held = await journal.flights()
        guard !held.isEmpty else { return [] }
        var covers: [JournalCover] = []
        for flight in flights where held.contains(flight.id) {
            if let cover = await cover(of: flight) { covers.append(cover) }
            if covers.count == limit { break }
        }
        return covers
    }

    /// Journal photos for the passport of `year` (nil: the whole history), in the order of the flights: one per
    /// flight, the latest flights first in line, then more of the same flights while there is room.
    public func prints(year: Int?, limit: Int) async -> [JournalPrint] {
        guard let journal else { return [] }
        let held = await journal.flights()
        guard !held.isEmpty else { return [] }
        let with = rows.filter { held.contains($0.id) && (year == nil || $0.localYear == year) }.sorted { $0.date > $1.date }.prefix(limit)
        var photos: [(flight: PastFlight, ids: [JournalPhoto.ID])] = []
        for flight in with { photos.append((flight, await journal.photos(for: flight.id).map(\.id))) }
        var picked: [(flight: PastFlight, id: JournalPhoto.ID)] = []
        for turn in 0..<limit {
            for (flight, ids) in photos where ids.indices.contains(turn) && picked.count < limit { picked.append((flight, ids[turn])) }
        }
        var prints: [JournalPrint] = []
        for (flight, id) in picked.sorted(by: { $0.flight.date < $1.flight.date }) {
            if let data = await journal.image(id, of: flight.id) { prints.append(JournalPrint(flight: flight, photo: id, image: data)) }
        }
        return prints
    }

    /// The flight's first journal photo; nil when it has none.
    public func cover(of flight: PastFlight) async -> JournalCover? {
        guard let journal else { return nil }
        let photos = await journal.photos(for: flight.id)
        guard let first = photos.first, let data = await journal.thumbnail(first.id, of: flight.id) else { return nil }
        return JournalCover(flight: flight, photo: first.id, thumbnail: data, count: photos.count)
    }

    /// The selected year's flights that arrived latest, most late first, ten at most (the delay page's list).
    public private(set) var mostDelayed: [PastFlight] = []

    /// The most flown aircraft type of the year, from the reference list when it knows the designator.
    public var mostFlownType: AircraftType? { aircraft.mostFlown.flatMap { reference.type($0.icaoType) } }

    /// The airline that flew the most flown type most often for this user: whose livery the card shows.
    public var mostFlownAirline: Airline? {
        guard let type = aircraft.mostFlown?.icaoType else { return nil }
        return topAirline(forType: type)
    }

    /// The airline this user flew a type with most often in the selected year: whose livery its side view wears.
    public func topAirline(forType type: String) -> Airline? {
        PassportPicks.topAirline(for: type, in: mappedInYear).flatMap { reference.airline($0) }
    }

    /// The types after the most flown one, by flights (the core's order), with their reference entry and the
    /// airline flown most on each: the ranking under the hero. At most `limit`.
    public func runnersUp(limit: Int = 4) -> [AircraftRank] {
        aircraft.typesByFlights.dropFirst().prefix(limit).map {
            AircraftRank(tally: $0, type: reference.type($0.icaoType), airline: topAirline(forType: $0.icaoType))
        }
    }

    public func load() async {
        if all.isEmpty, let cache {
            let cached = await cache.past()
            let savedAt = await cache.pastSavedAt()
            if all.isEmpty { all = cached }
            if savedAt != nil || !cached.isEmpty { hasCache = true }
        }
        do {
            all = try await history.pastFlights()
            error = nil; isOffline = false; lastUpdated = nil
            fetchedAt = Date.now; hasLoaded = true
            await cache?.save(past: all)
        } catch {
            self.error = error
            isOffline = error == .offline
            hasLoaded = true
            if isOffline, let cache { lastUpdated = await cache.pastSavedAt(); fetchedAt = lastUpdated }
        }
        await loadFacts()
    }

    /// Shows the followed flights that are over (`LandedFlights.isOver`) in the history straight away,
    /// until the server's archive row for each arrives with a later load.
    public func showLanded(_ followed: [Flight], now: Date = .now) {
        landed = followed.filter { LandedFlights.isOver($0, now: now) }
            .map { LandedFlights.pastFlight($0, airport: airport) }
            .sorted { $0.date > $1.date }
    }

    // MARK: Writes

    /// Why the last add, edit, delete or import failed; nil once one succeeds. The sheets show it.
    public private(set) var writeError: APIError?

    public func clearWriteError() { writeError = nil }

    /// Stores a flight added by hand; true once the server has it (the list shows it straight away).
    public func add(_ flight: PastFlight) async -> Bool {
        do {
            let stored = try await history.add(flight)
            await applied { $0.append(stored) }
            return true
        } catch {
            writeError = error
            return false
        }
    }

    /// Replaces a manual or imported flight; true once stored.
    public func update(_ flight: PastFlight) async -> Bool {
        do {
            let stored = try await history.update(flight)
            await applied { all in all = all.map { $0.id == stored.id ? stored : $0 } }
            return true
        } catch {
            writeError = error
            return false
        }
    }

    /// Deletes a flight from the history; true once gone. Its travel journal photos go with it.
    public func delete(_ id: PastFlight.ID) async -> Bool {
        do {
            try await history.delete(id)
            await journal?.removeAll(for: id)
            hidden.remove(id)
            await applied { all in all.removeAll { $0.id == id } }
            return true
        } catch {
            writeError = error
            return false
        }
    }

    /// What importing `data` would add, skip and leave out as duplicates of the history as loaded.
    public func importPreview(_ data: Data, now: Date = .now) throws(PastFlightImport.Failure) -> PastFlightImport.Preview {
        try PastFlightImport.preview(data, existing: rows, airport: airport, reference: reference, now: now)
    }

    /// Stores the flights of an import; the number stored, nil when any flight was not (`writeError`
    /// says why; the ones stored stay).
    public func importFlights(_ flights: [PastFlight]) async -> Int? {
        guard !flights.isEmpty else { return 0 }
        let outcome = await importFlights(flights, batchSize: HistoryImport.batchSize)
        return outcome.failed.isEmpty && !outcome.canceled ? outcome.stored.count : nil
    }

    /// Stores the flights of an import a batch at a time (`HistoryImport`), reporting progress after each.
    /// What was stored joins the history at the end, in one change, so the Passport's figures are worked
    /// out once; after any failure the history is loaded again, so it shows exactly what the server has.
    public func importFlights(_ flights: [PastFlight], batchSize: Int,
                              progress: @MainActor (HistoryImport.Progress) -> Void = { _ in }) async -> HistoryImport.Outcome {
        let outcome = await HistoryImport.run(flights, into: history, batchSize: batchSize, progress: progress)
        if !outcome.stored.isEmpty { await applied { $0 += outcome.stored } }
        if let first = outcome.failed.first {
            writeError = first.error
            await load()
        }
        return outcome
    }

    /// After a write the server accepted: applies its change to the loaded history (the figures follow)
    /// and saves the copy on the device.
    private func applied(_ change: (inout [PastFlight]) -> Void) async {
        writeError = nil
        change(&all)
        await cache?.save(past: all)
    }

    // MARK: Figures

    private func loadFacts() async {
        guard let factsService else { return }
        let regs = Array(Set(rows.compactMap(\.registration).filter { !$0.isEmpty })).sorted()
        guard regs != factsAskedFor else { return }
        factsAskedFor = regs
        let got: [AircraftFact]
        do {
            got = regs.isEmpty ? [] : try await factsService.facts(regs)
        } catch {
            // Asked again on the next load; the ages stay as they were meanwhile.
            if factsAskedFor == regs { factsAskedFor = nil }
            return
        }
        // A newer load may have asked for other tails meanwhile; its answer wins.
        guard factsAskedFor == regs else { return }
        facts = got
        recompute()
    }

    private func remap() {
        let had = years
        mapped = Self.mapped(rows, reference: reference, airport: airport)
        core = mapped.map(\.coreFlight)
        figures = [:]; schengenAnswer = nil; weekAnswer = nil
        years = Array(Set(mapped.map(\.localYear))).sorted(by: >)
        // The chosen year lost its last flight (deleted, or edited to another year): its chip is gone, so
        // the page goes back to All-Time instead of staying on an empty year nothing leads out of. Only a
        // year the history held before this change: a year chosen ahead of its flights is left alone.
        if let chosen = year, had.contains(chosen), !mapped.isEmpty, !mapped.contains(where: { $0.localYear == chosen }) {
            year = nil // its didSet recomputes
            return
        }
        recompute()
    }

    /// The lead tail's age in whole months (`aircraft.tails.first`), nil without its delivery date. The core
    /// gives no age per tail, so it runs on that tail's flights alone and its `newest` is the age. Asked for
    /// by the Aircraft Stats page only, and run off the main actor.
    public func leadTailAge() async -> UInt32? {
        guard let reg = aircraft.tails.first?.registration, !facts.isEmpty else { return nil }
        return await Self.age(of: reg, flights: core, facts: facts.map(\.coreFact), year: year.map(Int32.init),
                              asOf: Int64(asOf.timeIntervalSince1970))
    }

    @concurrent nonisolated private static func age(of reg: String, flights: [FlightCore.PastFlight],
                                                    facts: [FlightCore.AircraftFact], year: Int32?,
                                                    asOf: Int64) async -> UInt32? {
        let own = flights.filter { registrationKey($0.registration) == reg }
        let known = facts.filter { registrationKey($0.registration) == reg }
        guard !own.isEmpty, !known.isEmpty else { return nil }
        return FlightCore.computeAircraftStats(flights: own, year: year, types: [], facts: known, asOf: asOf).newest?.ageMonths
    }

    /// A registration as the core keys its tails (aircraft.rs `code`): trimmed, upper case, nil when empty.
    nonisolated static func registrationKey(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t.uppercased()
    }

    /// Everything the Passport shows for one year.
    private struct Figures {
        var flights: [PastFlight]
        var mappedInYear: [PastFlight]
        var stats: PassportStats
        var delayReport: DelayReport
        var detail: PassportDetail
        var aircraft: AircraftStats
        var emissions: (kilograms: Double, flights: Int)
        var privateFlights: PrivateFlights
        var mostDelayed: [PastFlight]
    }

    private func recompute() {
        let f = figures[year] ?? work(out: year)
        figures[year] = f
        flights = f.flights; mappedInYear = f.mappedInYear; stats = f.stats; delayReport = f.delayReport
        detail = f.detail; aircraft = f.aircraft; emissions = f.emissions; mostDelayed = f.mostDelayed
        privateFlights = f.privateFlights
        revision += 1
    }

    private func work(out year: Int?) -> Figures {
        let y = year.map(Int32.init)
        let kept = rows.filter { year == nil || $0.localYear == year }.sorted { $0.date > $1.date }
        return Figures(
            flights: kept, mappedInYear: mapped.filter { year == nil || $0.localYear == year },
            stats: PassportStats.compute(core: core, year: year), delayReport: DelayReport.compute(mapped, year: year),
            detail: FlightCore.computePassportDetail(flights: core, year: y, countries: countries),
            aircraft: FlightCore.computeAircraftStats(flights: core, year: y, types: types, facts: facts.map(\.coreFact),
                                                      asOf: Int64(asOf.timeIntervalSince1970)),
            emissions: FlightEmissions.total(kept), privateFlights: PrivateFlights(kept), mostDelayed: PassportPicks.mostDelayed(kept))
    }
}

/// How many private flights were flown (`PastFlight.isPrivate`) and for how long.
public struct PrivateFlights: Equatable, Sendable {
    public var count: Int
    /// The sum of the known block times.
    public var minutes: Int

    public init(count: Int, minutes: Int) { self.count = count; self.minutes = minutes }

    /// Over `flights`, canceled ones left out.
    init(_ flights: [PastFlight]) {
        let flown = flights.filter { $0.isPrivate && $0.status != .canceled }
        self.init(count: flown.count, minutes: flown.compactMap(\.blockMinutes).reduce(0, +))
    }
}

/// One row of the aircraft ranking: the core's tally for a type, its reference entry and its livery.
public struct AircraftRank: Sendable, Equatable {
    public var tally: TypeTally
    public var type: AircraftType?
    public var airline: Airline?
}
