import Foundation
import Observation

@MainActor @Observable
public final class AirportStore {
    public private(set) var airport: Airport?
    public private(set) var departures: AirportBoard?
    public private(set) var arrivals: AirportBoard?
    public private(set) var stats: (departures: DelayStats, arrivals: DelayStats)?
    public private(set) var weather: Weather?
    /// The security wait per checkpoint; nil outside the US or when it failed (never an error banner).
    public private(set) var security: SecurityWait?
    /// The FAA's live programs (ground stops, delay programs, closures); nil outside the US or on failure.
    public private(set) var programs: AirportPrograms?
    /// Decoded NOTAMs; nil until the backend has the FAA NOTAM key, or on failure.
    public private(set) var notams: NotamReport?
    /// The board provider's live numbers (`airport-stats`). `available` false: the backend has none, and the
    /// card shows its "needs a data plan" note instead of the boards and every number made from them.
    public private(set) var liveStats: AirportLiveStats?
    /// The decoded METAR words and the FAA programs (`airport-weather`), for the status card.
    public private(set) var overview: AirportOverview?
    /// The user and friends who share their Passport, by flights through this airport.
    public private(set) var regulars: [RunwayRegular] = []
    public private(set) var fetchedAt: [BoardKind: Date] = [:]
    public private(set) var error: APIError?

    private let code: String
    private let service: any AirportService
    private let securityService: any SecurityWaitService
    private let faaService: any FAAService
    private let overviewService: any AirportOverviewService
    private let patience: Duration

    /// - Parameters:
    ///   - security: the security wait; the default asks nothing and shows no Security section.
    ///   - faa: FAA programs and NOTAMs; the default asks nothing and shows none.
    ///   - patience: how long a slow part may hold back the others.
    public init(code: String, airports: any AirportService,
                security: any SecurityWaitService = UnavailableSecurityWaitService(),
                faa: any FAAService = UnavailableFAAService(),
                overview: any AirportOverviewService = UnavailableAirportOverviewService(),
                patience: Duration = .seconds(3)) {
        self.code = code; self.service = airports; self.securityService = security; self.faaService = faa
        self.overviewService = overview; self.patience = patience
    }

    /// The overall status from the FAA programs, the weather and the provider's numbers.
    public var status: AirportStatus {
        let live = liveStats.flatMap { l in
            l.available ? AirportLiveSummary(icao: l.icao, departures: l.departures?.brief, arrivals: l.arrivals?.brief,
                                             stale: l.stale) : nil
        }
        return AirportStatus.of(overview, live: live, assessment: programs?.assessment)
    }

    /// True once the backend said it has no board provider: no boards, no delay numbers, a calm note instead.
    public var needsDataPlan: Bool { liveStats?.available == false }

    /// True once the first load has finished: the card waits for it, then shows every part at once.
    public private(set) var hasLoaded = false

    /// The answers of one load, as they come; nil until a part has answered.
    private struct Answers {
        var airport: Result<Airport, APIError>?
        var live: AirportLiveStats?
        var overview: AirportOverview?
        var regulars: [RunwayRegular]?
        var departures: Result<AirportBoard, APIError>?
        var arrivals: Result<AirportBoard, APIError>?
        var stats: Result<(fetchedAt: Date, stale: Bool, departures: DelayStats, arrivals: DelayStats), APIError>?
        var weather: Result<(fetchedAt: Date, stale: Bool, weather: Weather), APIError>?
        var security: SecurityWait?
        var programs: AirportPrograms?
        var notams: NotamReport?
    }

    /// Loads every part at the same time and shows them together, so the card fills in one go rather than
    /// section after section. A failing part keeps its previous value and sets `error`. A part that keeps the
    /// others waiting past `patience` (a board being rebuilt can take many seconds) is left behind: the card
    /// shows without it, and it joins when it answers.
    public func load() async {
        let code = self.code, service = self.service, overviewService = self.overviewService
        let securityService = self.securityService, faaService = self.faaService, patience = self.patience
        @Sendable func result<T>(_ work: () async throws(APIError) -> T) async -> Result<T, APIError> {
            do { return .success(try await work()) } catch { return .failure(error) }
        }
        typealias Fill = @Sendable (inout Answers) -> Void
        var got = Answers()
        await withTaskGroup(of: Fill?.self) { group in
            // Asked with the rest: without a board provider the boards fail quietly and are dropped below.
            let parts: [@Sendable () async -> Fill] = [
                { let r = await result { () async throws(APIError) in try await service.airport(code) }; return { $0.airport = r } },
                { let r = try? await overviewService.liveStats(code); return { $0.live = r } },
                { let r = try? await overviewService.overviews([code]).first; return { $0.overview = r } },
                {
                    let icao = (try? await service.airport(code))?.id ?? code
                    let r = try? await overviewService.regulars(icao)
                    return { $0.regulars = r }
                },
                { let r = await result { () async throws(APIError) in try await service.board(code, .departures) }; return { $0.departures = r } },
                { let r = await result { () async throws(APIError) in try await service.board(code, .arrivals) }; return { $0.arrivals = r } },
                { let r = await result { () async throws(APIError) in try await service.stats(code) }; return { $0.stats = r } },
                { let r = await result { () async throws(APIError) in try await service.weather(code) }; return { $0.weather = r } },
                { let r = try? await securityService.securityWait(airport: code); return { $0.security = r } },
                { let r = try? await faaService.programs(airport: code); return { $0.programs = r } },
                { let r = try? await faaService.notams(airport: code); return { $0.notams = r } },
            ]
            for part in parts { group.addTask { await part() } }
            group.addTask { try? await Task.sleep(for: patience); return nil }
            var waiting = parts.count, late = false
            for await fill in group {
                if let fill { fill(&got); waiting -= 1 } else { late = true }
                if waiting == 0 { break }
                if late { show(got, complete: false) }
            }
            group.cancelAll()
        }
        show(got, complete: true)
    }

    /// Puts the answers on the card. Before every part has answered no error shows: the live numbers decide
    /// whether a board that failed matters at all.
    private func show(_ got: Answers, complete: Bool) {
        var firstError: APIError?
        func note(_ e: APIError) { if firstError == nil { firstError = e } }
        switch got.airport { case .success(let v)?: airport = v; case .failure(let e)?: note(e); case nil: break }
        if let live = got.live { liveStats = live }
        if let o = got.overview { overview = o }
        if let r = got.regulars { regulars = r }
        switch got.weather {
        case .success(let v)?: weather = v.weather; fetchedAt[.weather] = v.fetchedAt
        case .failure(let e)?: note(e)
        case nil: break
        }
        if !needsDataPlan {
            switch got.departures {
            case .success(let b)?: departures = b; fetchedAt[.departures] = b.fetchedAt
            case .failure(let e)?: note(e)
            case nil: break
            }
            switch got.arrivals {
            case .success(let b)?: arrivals = b; fetchedAt[.arrivals] = b.fetchedAt
            case .failure(let e)?: note(e)
            case nil: break
            }
            switch got.stats {
            case .success(let v)?: stats = (v.departures, v.arrivals); fetchedAt[.stats] = v.fetchedAt
            case .failure(let e)?: note(e)
            case nil: break
            }
            // The provider's summary stands in for board stats it could not give (an airport without a board).
            if stats == nil, let d = liveStats?.departures, let a = liveStats?.arrivals {
                stats = (d.delayStats, a.delayStats)
                if let at = liveStats?.fetchedAt { fetchedAt[.stats] = at }
                if firstError == .notFound { firstError = nil }
            }
        }
        // Niceties: a failure keeps what the section shows and sets no error.
        if let sec = got.security { security = sec }
        if let prog = got.programs { programs = prog }
        if let nots = got.notams { notams = nots }
        if complete { error = firstError }
        hasLoaded = true
    }
}
