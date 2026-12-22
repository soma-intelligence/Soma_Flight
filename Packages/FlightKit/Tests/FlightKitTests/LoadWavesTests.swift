import Foundation
import Supabase
import Synchronization
import Testing
@testable import FlightKit

/// Requests that must be on their way together: each one waits here for the others before it answers. Asked one
/// after another they never meet, and `met` stays false.
private actor Meeting {
    private let expected: Set<String>
    private let limit: Duration
    private var here: Set<String> = []
    private(set) var met = false

    init(_ expected: Set<String>, limit: Duration = .seconds(2)) { self.expected = expected; self.limit = limit }

    func arrive(_ name: String) async {
        here.insert(name)
        let end = ContinuousClock.now + limit
        while !here.isSuperset(of: expected), ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        if here.isSuperset(of: expected) { met = true }
    }
}

/// The seeded flights, whose four reads for one flight wait for each other.
private struct MeetingFlights: FlightService {
    let inner = FakeFlightService()
    let meeting: Meeting
    var flightFails = false

    func lookup(_ query: FlightQuery) async throws(APIError) -> [Flight] { try await inner.lookup(query) }
    func followed() async throws(APIError) -> [Flight] { try await inner.followed() }
    func follow(_ id: Flight.ID, notify: Bool) async throws(APIError) { try await inner.follow(id, notify: notify) }
    func unfollow(_ id: Flight.ID) async throws(APIError) { try await inner.unfollow(id) }
    func saveFollowDetails(_ id: Flight.ID, _ details: FollowDetails) async throws(APIError) {
        try await inner.saveFollowDetails(id, details)
    }
    func updates(for ids: [Flight.ID]) -> AsyncStream<Flight> { inner.updates(for: ids) }

    func flight(_ id: Flight.ID) async throws(APIError) -> Flight {
        await meeting.arrive("flight")
        if flightFails { throw .providerUnavailable }
        return try await inner.flight(id)
    }
    func notifies(_ id: Flight.ID) async throws(APIError) -> Bool? {
        await meeting.arrive("notifies")
        return try await inner.notifies(id)
    }
    func followDetails(_ id: Flight.ID) async throws(APIError) -> FollowDetails? {
        await meeting.arrive("details")
        return try await inner.followDetails(id)
    }
    func events(_ id: Flight.ID) async throws(APIError) -> [FlightEvent] {
        await meeting.arrive("events")
        return try await inner.events(id)
    }
}

/// The seeded airports; the parts named in `meeting` wait for each other, `stuck` answers after ten seconds.
private struct SlowAirports: AirportOverviewService {
    let inner = FakeAirportOverviewService()
    var meeting: Meeting?
    var stuck = false

    func overviews(_ codes: [String]) async throws(APIError) -> [AirportOverview] {
        await meeting?.arrive("overviews")
        return try await inner.overviews(codes)
    }
    func liveSummaries(_ codes: [String]) async throws(APIError) -> AirportLiveList { try await inner.liveSummaries(codes) }
    func liveStats(_ code: String) async throws(APIError) -> AirportLiveStats? {
        if stuck { try? await Task.sleep(for: .seconds(10)) }
        return try await inner.liveStats(code)
    }
    func regulars(_ code: String) async throws(APIError) -> [RunwayRegular] {
        await meeting?.arrive("regulars")
        return try await inner.regulars(code)
    }
}

/// An account whose photo takes ten seconds to download.
private struct SlowPhoto: ProfileService {
    let profile: UserProfile

    func identity() async -> AccountIdentity? { nil }
    func load() async throws(APIError) -> UserProfile { profile }
    func save(firstName: String?, lastName: String?, displayName: String?, emoji: String?,
              onboarded: Bool) async throws(APIError) -> UserProfile { profile }
    func uploadAvatar(_ jpeg: Data) async throws(APIError) -> UserProfile { profile }
    func removeAvatar() async throws(APIError) -> UserProfile { profile }
    func avatar() async throws(APIError) -> Data? {
        try? await Task.sleep(for: .seconds(10))
        return Data([1])
    }
    func friendAvatars() async throws(APIError) -> [FriendAvatarRef] { [] }
    func friendAvatarData(_ refs: [FriendAvatarRef]) async throws(APIError) -> [UUID: Data] { [:] }
    func providerPhoto(_ url: URL) async -> Data? { nil }
}

private final class Counter: Sendable {
    private let value = Mutex(0)
    var count: Int { value.withLock { $0 } }
    func add() { value.withLock { $0 += 1 } }
}

/// What the network costs a screen is round trips: these hold the ones that can go out together to one.
@Suite @MainActor struct LoadWavesTests {
    @Test func openingAFlightAsksForEverythingAtOnce() async throws {
        let meeting = Meeting(["flight", "notifies", "details", "events"])
        let service = MeetingFlights(meeting: meeting)
        let flight = try #require(try await service.followed().first)
        let store = FlightDetailStore(id: flight.id, flights: service, airports: FakeAirportService())
        await store.load()
        #expect(await meeting.met)
        #expect(store.flight?.id == flight.id)
        #expect(store.notify != nil)
        #expect(store.details != nil)
        #expect(!store.events.isEmpty)
        #expect(store.origin?.id == flight.originIcao)
        #expect(store.error == nil && store.sectionErrors.isEmpty)
    }

    /// A flight opened from an airport's board has no row yet: finding it is billed, so its page asks once.
    @Test func callsThatNeedTheSameFlightShareOneLookup() async throws {
        let config = SupabaseConfig(url: try #require(URL(string: "https://example.invalid")), anonKey: "key")
        let service = SupabaseFlightService(backend: SupabaseBackend(config: config, authStorage: MemoryAuthStorage()),
                                            airport: { _ in nil })
        let board = UUID(), real = UUID()
        let lookups = Counter()
        @Sendable func page() async throws(APIError) -> Flight.ID {
            try await service.shared(board) { () async throws(APIError) in
                lookups.add()
                try? await Task.sleep(for: .milliseconds(100))
                return real
            }
        }
        async let a = page(), b = page(), c = page(), d = page()
        let found = try await [a, b, c, d]
        #expect(found == Array(repeating: real, count: 4))
        #expect(lookups.count == 1)
    }

    /// The flight itself failed: what came back with it is dropped, as when nothing else was asked.
    @Test func aFlightThatFailsKeepsThePageAsItWas() async throws {
        let service = MeetingFlights(meeting: Meeting([]), flightFails: true)
        let flight = try #require(try await service.followed().first)
        let store = FlightDetailStore(id: flight.id, flights: service, airports: FakeAirportService())
        store.seed(flight)
        await store.load()
        #expect(store.error == .providerUnavailable)
        #expect(store.flight == flight)
        #expect(store.events.isEmpty && store.notify == nil && store.details == nil)
    }

    @Test func anAirportAsksForItsRegularsWithTheRest() async throws {
        let meeting = Meeting(["overviews", "regulars"])
        let store = AirportStore(code: "SFO", airports: FakeAirportService(), overview: SlowAirports(meeting: meeting))
        await store.load()
        #expect(await meeting.met)
        #expect(!store.regulars.isEmpty)
    }

    /// One slow source does not hold the airport's page: the rest shows after the wait, the slow part when it comes.
    @Test func aStuckSourceDoesNotHoldTheAirport() async throws {
        let store = AirportStore(code: "SFO", airports: FakeAirportService(), overview: SlowAirports(stuck: true),
                                 patience: .milliseconds(200))
        let load = Task { await store.load() }
        defer { load.cancel() }
        for _ in 0..<400 where !store.hasLoaded { try await Task.sleep(for: .milliseconds(10)) }
        #expect(store.hasLoaded)
        #expect(store.airport != nil && store.weather != nil && store.departures != nil)
        #expect(store.liveStats == nil)
    }

    /// The quick label test hides exactly the airports the core's distance would.
    @Test func airportLabelsMatchTheCoresDistance() {
        let all = AirportDirectory.bundled().all
        for step in [1, 7, 31] {
            let airports = Array(stride(from: 0, to: all.count, by: step).prefix(400).map { all[$0] })
            #expect(GlobeContent.labelHidden(airports) == HotPathBenchmarks.labelHiddenBefore(airports))
        }
    }

    /// A first launch on a new phone: the home opens on the profile's answer, not after the photo's download.
    @Test func thePhotoDoesNotHoldTheHome() async throws {
        let user = UUID()
        let profile = UserProfile(userId: user, displayName: "Ada", avatarPath: "photo.jpg", onboardedAt: .now)
        let store = ProfileStore(service: SlowPhoto(profile: profile))
        let prepare = Task { await store.prepare(owner: user) }
        defer { prepare.cancel() }
        for _ in 0..<400 where store.profile == nil { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(store.gate == .hidden)
        #expect(store.photo == nil)
    }
}
