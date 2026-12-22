import Foundation
import Testing
@testable import FlightKit

/// The Passport is there to remember (owner, 2026-12-22): the flight of this week in an earlier year, and the
/// journal's photos on the Passport tab instead of only inside each flight.
@MainActor @Suite struct PassportMemoriesTests {
    static let utc = TimeZone.gmt

    static func day(_ iso: String) -> Date { try! Date(iso + "T12:00:00Z", strategy: .iso8601) }

    static func flight(_ iso: String, _ ident: String = "AF84", status: PastFlightStatus = .completed,
                       tz: String? = nil) -> PastFlight {
        var f = PastFlight(date: day(iso), ident: ident, originIcao: "LFPG", destinationIcao: "KSFO", distanceKm: 8_950)
        f.status = status
        f.originTz = tz
        return f
    }

    private func pick(_ flights: [PastFlight], on iso: String) -> PastFlight? {
        PassportMemories.thisWeek(flights, now: Self.day(iso), zone: Self.utc)
    }

    @Test func picksTheNearestAnniversaryThenTheLatestYear() {
        let near = Self.flight("2024-12-21"), exact = Self.flight("2023-12-22"), older = Self.flight("2021-12-22")
        #expect(pick([near, exact, older], on: "2026-12-22")?.id == exact.id)
        #expect(pick([near], on: "2026-12-22")?.id == near.id)
        #expect(pick([], on: "2026-12-22") == nil)
    }

    @Test func threeDaysEitherSideAndNoFurther() {
        #expect(pick([Self.flight("2025-12-19")], on: "2026-12-22") != nil)
        #expect(pick([Self.flight("2025-12-25")], on: "2026-12-22") != nil)
        #expect(pick([Self.flight("2025-12-18")], on: "2026-12-22") == nil)
        #expect(pick([Self.flight("2025-12-26")], on: "2026-12-22") == nil)
    }

    @Test func leavesOutTheTripJustFlownAndCanceledFlights() {
        #expect(pick([Self.flight("2026-12-21")], on: "2026-12-22") == nil, "this week, not a memory yet")
        #expect(pick([Self.flight("2025-12-22", status: .canceled)], on: "2026-12-22") == nil)
        #expect(pick([Self.flight("2025-12-22", status: .diverted)], on: "2026-12-22") != nil)
    }

    @Test func worksAcrossNewYearAndOnLeapDays() {
        #expect(pick([Self.flight("2024-12-31")], on: "2027-01-01") != nil)
        #expect(pick([Self.flight("2025-01-02")], on: "2026-12-31") != nil)
        #expect(pick([Self.flight("2024-02-29")], on: "2027-02-28") != nil)
    }

    /// 01:00 in Tokyo on the 26th is still the 25th in UTC: the day is the one on the departure board.
    @Test func readsTheDayAtTheDepartureAirport() {
        var f = Self.flight("2025-12-25", tz: "Asia/Tokyo")
        f.date = try! Date("2025-12-25T16:00:00Z", strategy: .iso8601)
        #expect(pick([f], on: "2026-12-22") == nil)
        #expect(pick([f], on: "2026-12-23") != nil)
    }

    @Test func saysHowManyYearsAgo() {
        let now = Self.day("2026-12-22")
        #expect(PassportMemories.ago(Self.flight("2025-12-24"), now: now) == "1 year ago this week")
        #expect(PassportMemories.ago(Self.flight("2023-12-20"), now: now) == "3 years ago this week")
        // Across New Year: flown in January, remembered in December.
        #expect(PassportMemories.ago(Self.flight("2025-01-02"), now: Self.day("2026-12-31")) == "2 years ago this week")
    }

    @Test func theStoreFollowsItsHistory() async {
        let store = PassportStore(history: FakeHistoryService(limit: 0))
        await store.load()
        let now = Self.day("2026-12-22")
        #expect(store.thisWeek(on: now, in: Self.utc) == nil)
        #expect(await store.add(Self.flight("2025-12-22")))
        let found = store.thisWeek(on: now, in: Self.utc)
        #expect(found != nil)
        store.hide(found!.id)
        #expect(store.thisWeek(on: now, in: Self.utc) == nil)
    }

    @Test func coversAreTheYearsFlightsWithPhotosNewestFirst() async throws {
        let journal = TravelJournalShelf.inMemory().journal(for: nil)
        let store = PassportStore(history: FakeHistoryService(limit: 0), journal: journal)
        await store.load()
        for (iso, ident) in [("2025-03-01", "AF84"), ("2026-05-01", "UA990"), ("2026-06-01", "BA1")] {
            #expect(await store.add(Self.flight(iso, ident)))
        }
        #expect(await store.photoCovers().isEmpty)
        let image = TravelJournalTests.photo(width: 600, height: 400)
        func id(_ ident: String) throws -> UUID { try #require(store.flights.first { $0.ident == ident }).id }
        let first = try await journal.add(image, to: id("AF84"))
        _ = try await journal.add(image, to: id("AF84"))
        _ = try await journal.add(image, to: id("UA990"))
        let covers = await store.photoCovers()
        #expect(covers.map(\.flight.ident) == ["UA990", "AF84"])
        #expect(covers.last?.photo == first.id, "the trip's first photo")
        #expect(covers.map(\.count) == [1, 2])
        #expect(await store.photoCovers(limit: 1).count == 1)
        store.year = 2025
        #expect(await store.photoCovers().map(\.flight.ident) == ["AF84"])
    }

    @Test func theDiskJournalListsItsFlights() async throws {
        let dir = TravelJournalTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = TravelJournalShelf(directory: dir).journal(for: UUID())
        #expect(await journal.flights().isEmpty)
        let a = UUID(), b = UUID()
        let image = TravelJournalTests.photo(width: 600, height: 400)
        let only = try await journal.add(image, to: a)
        _ = try await journal.add(image, to: b)
        #expect(await journal.flights() == [a, b])
        await journal.remove(only.id, from: a)
        #expect(await journal.flights() == [b])
    }

    /// What the text cuts of 21 December took away and nothing else on the screen said.
    @Test func friendsSinceIsBack() {
        let june = Self.day("2025-06-14")
        #expect(FriendFacts.since(june) == "Friends since June 2025")
    }
}
