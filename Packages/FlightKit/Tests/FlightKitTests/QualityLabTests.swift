#if DEBUG
import Testing
@testable import FlightKit

@MainActor
struct QualityLabTests {
    @Test func repeatedOfflineGlobeReadsKeepTheSamePlane() async throws {
        let home = HomeModel(env: try await launch("offline"))
        await home.myFlights.load()
        let first = home.globe
        #expect(first.planes.contains { $0.isEstimated })
        var samples = [Double]()
        for _ in 0..<5 {
            var total = 0
            let start = ContinuousClock.now
            for _ in 0..<100 { total += home.globe.planes.count }
            let elapsed = start.duration(to: .now).components
            samples.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
            #expect(total == 100 * first.planes.count)
        }
        print("100 offline globe reads ms: \(samples)")
        #expect(home.globe == first)
    }
    private func launch(_ scenario: String) async throws -> AppEnvironment {
        try await AppEnvironment.forLaunch(arguments: ["-useFakes", "YES", "-qualityLab", scenario])
    }

    @Test func coldOfflineHasNoInventedFlights() async throws {
        let env = try await launch("coldOffline")
        let list = env.makeMyFlightsStore(owner: nil)
        await list.load()
        #expect(list.isOffline)
        #expect(!list.isLoading)
        #expect(list.live.isEmpty && list.upcoming.isEmpty)
        #expect(!list.isShowingCache)
    }

    @Test func savedFlightsSurviveRepeatedFailures() async throws {
        let env = try await launch("offline")
        let list = env.makeMyFlightsStore(owner: nil)
        await list.load()
        let original = try #require(list.live.first)
        #expect(list.isShowingCache && list.isOffline)
        await list.load()
        #expect(list.live.first == original)
        #expect(list.isOffline)
        await #expect(throws: APIError.offline) { try await env.flights.flight(original.id) }
    }

    @Test func serverFailureKeepsCacheButDoesNotClaimOffline() async throws {
        let env = try await launch("server")
        let list = env.makeMyFlightsStore(owner: nil)
        await list.load()
        #expect(list.error == .providerUnavailable)
        #expect(!list.isOffline)
        #expect(list.isShowingCache && !list.live.isEmpty)
    }

    @Test func missingEventsDoNotBreakFlight() async throws {
        let env = try await launch("partial")
        let rows = try await env.flights.followed()
        let flight = try #require(rows.first)
        let detail = env.makeFlightDetailStore(id: flight.id, owner: nil)
        await detail.load()
        #expect(detail.flight?.id == flight.id)
        #expect(detail.error == nil)
        #expect(detail.sectionErrors[.events] == .providerUnavailable)
    }

    @Test func staleDataNeverOverwritesNewerLiveData() async throws {
        let env = try await launch("stale")
        let list = env.makeMyFlightsStore(owner: nil)
        await list.load()
        let old = try #require(list.live.first)
        #expect(old.updatedAt.timeIntervalSinceNow < -14_000)
        await env.setLabScenario(.normal)
        await list.load()
        let live = try #require(list.live.first)
        #expect(live.updatedAt > old.updatedAt)
        await env.setLabScenario(.stale)
        await list.load()
        #expect(list.live.first == live)
    }

    @Test func offlineFailureDoesNotLoseUnsavedChanges() async throws {
        let env = try await launch("normal")
        let flight = try #require(try await env.flights.followed().first)
        var change = FollowDetails.empty
        change.notes = "Meeting at arrivals"
        let draft = change
        await env.setLabScenario(.offline)
        await #expect(throws: APIError.offline) { try await env.flights.saveFollowDetails(flight.id, draft) }
        await env.setLabScenario(.normal)
        #expect(try await env.flights.followDetails(flight.id)?.notes == nil)
        try await env.flights.saveFollowDetails(flight.id, draft)
        #expect(try await env.flights.followDetails(flight.id)?.notes == draft.notes)
    }

    /// Seat, booking code and notes are looked up at the desk, where the network is worst.
    @Test func bookingDetailsStayReadableOffline() async throws {
        let env = try await launch("offline")
        let flight = try #require(await env.cache.flights().first { $0.position != nil })
        let detail = env.makeFlightDetailStore(id: flight.id, owner: nil)
        await detail.load()
        #expect(detail.error == .offline)
        #expect(detail.details?.seat == "12A")
        #expect(detail.details?.bookingCode == "QX7M2P")
        #expect(detail.details?.notes == "Lounge on the upper level")
    }

    /// An edit made after the flight was kept is what shows with no network, not the older copy.
    @Test func theLastSavedBookingIsTheOneKept() async throws {
        let env = try await launch("normal")
        let flight = try #require(try await env.flights.followed().first { $0.position != nil })
        let online = env.makeFlightDetailStore(id: flight.id, owner: nil)
        await online.load()
        #expect(await online.saveDetails(FollowDetails(seat: "31K")))
        await env.setLabScenario(.offline)
        let offline = env.makeFlightDetailStore(id: flight.id, owner: nil)
        await offline.load()
        #expect(offline.details?.seat == "31K")
    }

    /// "Its booking code, seat and notes will be removed": from the offline copy too, here or when the flight
    /// leaves the list on another device.
    @Test(arguments: [true, false])
    func bookingDetailsLeaveTheDeviceWithTheFlight(_ here: Bool) async throws {
        let env = try await launch("offline")
        await env.setLabScenario(.normal)
        let flight = try #require(try await env.flights.followed().first { $0.position != nil })
        #expect(await env.cache.pack(for: flight.id)?.details?.seat == "12A")
        if here {
            let detail = env.makeFlightDetailStore(id: flight.id, owner: nil)
            await detail.load()
            #expect(await detail.stopTracking())
        } else {
            try await env.flights.unfollow(flight.id)
            await env.makeMyFlightsStore(owner: nil).load()
        }
        #expect(await env.cache.pack(for: flight.id) != nil)
        #expect(await env.cache.pack(for: flight.id)?.details == nil)
    }

    /// The launch gate takes the home off screen while it reads the profile, which cancels the view's task:
    /// the first load goes on, and its cancellation never reads as an outage.
    @Test func aHomeTakenOffScreenKeepsLoading() async throws {
        let home = HomeModel(env: try await launch("coldSlow"))
        let view = Task { await home.start() }
        for _ in 0..<200 where !home.myFlights.isLoading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(home.myFlights.isLoading)
        view.cancel()
        try await Task.sleep(for: .milliseconds(300))
        #expect(home.myFlights.error == nil)
        #expect(home.passport.error == nil)
        #expect(home.myFlights.isLoading)
    }

    /// One slow answer holds back its own tab only.
    @Test func passportAndFriendsDoNotWaitForMyFlights() async throws {
        let env = try await launch("normal")
        await (env.flights as? FakeFlightService)?.setLabScenario(.coldSlow)
        let home = HomeModel(env: env)
        let load = Task { await home.load() }
        for _ in 0..<300 where !(home.passport.hasLoaded && home.friends.hasLoaded) {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(home.passport.hasLoaded)
        #expect(home.friends.hasLoaded)
        #expect(!home.myFlights.hasLoaded)
        load.cancel()
    }

    /// A refused save shows nothing old: its words never promise a last update.
    @Test(arguments: [APIError.offline, .providerUnavailable])
    func refusedSavesNeverPromiseALastUpdate(_ error: APIError) async throws {
        let expected = error.saveMessage
        #expect(expected.hasPrefix("Not saved. "))
        #expect(PastFlightEditorModel.message(error) == expected)
        #expect(ConnectionCopy.followFailed(error) == error.message(hasContent: false))

        let env = try await launch("normal")
        let service = try #require(env.flights as? FakeFlightService)
        let flight = try #require(try await service.followed().first)
        let detail = env.makeFlightDetailStore(id: flight.id, owner: nil)
        await detail.load()
        let notes = DetailEditModel(field: .notes, details: .empty)
        notes.text = "Meet at arrivals"
        await service.setNextError(error)
        #expect(await notes.save(to: detail) == false)
        #expect(notes.error == expected)
        #expect(notes.text == "Meet at arrivals")
    }

    /// Passport and Friends have no search to blame.
    @Test func theRateLimitReadsTheSameOnEveryScreen() {
        #expect(APIError.rateLimited.message == "Too many requests. Try again in a few minutes.")
    }

    @Test func friendsKnowHowOldTheirListIs() async throws {
        let env = try await launch("normal")
        let online = env.makeFriendsStore(owner: nil)
        #expect(online.fetchedAt == nil)
        await online.load()
        let loaded = try #require(online.fetchedAt)
        await env.setLabScenario(.offline)
        await online.load()
        #expect(online.fetchedAt == loaded)
        #expect(online.isOffline)

        let cold = env.makeFriendsStore(owner: nil)
        await cold.load()
        #expect(cold.isShowingCache && cold.isOffline)
        #expect(cold.fetchedAt == cold.cachedAt)
        #expect(cold.fetchedAt != nil)
    }
}
#endif
