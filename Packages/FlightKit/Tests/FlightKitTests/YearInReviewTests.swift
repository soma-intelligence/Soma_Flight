import CoreGraphics
import Foundation
import Testing
@testable import FlightKit

/// The figures behind the year's passport, worked out on the device.
@Suite struct YearInReviewTests {
    /// 2025-03-10 08:00 UTC.
    static let t0 = Date(timeIntervalSince1970: 1_741_593_600)
    static func day(_ n: Double) -> Date { t0.addingTimeInterval(n * 86_400) }
    /// Mid 2025 and mid 2026, for "so far".
    static let in2025 = Date(timeIntervalSince1970: 1_751_328_000)
    static let in2026 = Date(timeIntervalSince1970: 1_782_864_000)

    static func leg(_ from: String, _ to: String, day n: Double, airline: String = "AFR", ident: String = "AF84",
                    km: Int, block: Int? = 120, status: PastFlightStatus = .completed) -> PastFlight {
        PastFlight(date: day(n), ident: ident, originIcao: from, destinationIcao: to, airline: airline,
                   aircraftType: "A359", distanceKm: km, blockMinutes: block, status: status, originTz: "UTC")
    }

    static let year2025: [PastFlight] = [
        leg("KSFO", "LFPG", day: 0, km: 8_950, block: 640),
        leg("LFPG", "KSFO", day: 10, km: 8_950, block: 680),
        leg("KSFO", "KLAX", day: 40, airline: "UAL", ident: "UA1", km: 540, block: 85),
        leg("KSFO", "RJTT", day: 120, airline: "ANA", ident: "NH7", km: 8_270, block: 660, status: .canceled),
    ]
    static let year2024 = [leg("KSFO", "KLAX", day: -300, airline: "UAL", ident: "UA1", km: 540)]

    private func review(_ flights: [PastFlight], _ year: Int = 2025) throws -> YearInReview {
        try #require(YearInReview.make(flights, year: year, now: Self.in2026, timeZone: .gmt))
    }

    @Test func countsTheYear() throws {
        let r = try review(Self.year2025)
        #expect(r.flights == 3, "the canceled flight counts for nothing")
        #expect(r.distanceKm == 8_950 * 2 + 540)
        #expect(r.flightMinutes == 640 + 680 + 85)
        #expect(Set(r.airports) == ["KSFO", "LFPG", "KLAX"] && Set(r.countries) == ["US", "FR"])
        #expect(r.airlines.map(\.code) == ["AFR", "UAL"] && r.airlines.map(\.flights) == [2, 1])
        #expect(!r.isSoFar)
        #expect(YearInReview.make(Self.year2025, year: 2025, now: Self.in2025, timeZone: .gmt)?.isSoFar == true)
    }

    @Test func longestAgainstShortest() throws {
        let r = try review(Self.year2025)
        #expect(r.longest?.distanceKm == 8_950 && r.shortest?.distanceKm == 540)
        #expect(abs(try #require(r.stretch) - 8_950.0 / 540) < 0.001)
        #expect(r.pages == YearInReview.Page.allCases)
        // One flight, or flights all as long, have nothing to compare.
        let one = try review([Self.year2025[0]])
        #expect(one.stretch == nil && !one.pages.contains(.longest))
    }

    @Test func againstTheYearBefore() throws {
        #expect(try review(Self.year2025).previous == nil)
        let r = try review(Self.year2025 + Self.year2024)
        #expect(r.previous == .init(distanceKm: 540, airports: 2, airlines: 1))
        #expect(YearInReviewFacts.distanceChange(r, .km) == "17,900 km more than last year")
        #expect(YearInReviewFacts.countChange(3, 2) == "1 more than last year")
        #expect(YearInReviewFacts.countChange(2, 5) == "3 fewer than last year")
        #expect(YearInReviewFacts.countChange(2, 2) == "Same as last year")
        #expect(YearInReviewFacts.countChange(2, nil) == nil, "a first year has nothing to be compared with")
    }

    @Test func theMainAirportAndWhereItsFlightsWent() throws {
        let home = try #require(try review(Self.year2025).home)
        #expect(home.icao == "KSFO" && home.flights == 3)
        #expect(home.spokes.map(\.icao) == ["LFPG", "KLAX"] && home.spokes.map(\.flights) == [2, 1])
        // Paris leaves San Francisco to the north-east, Los Angeles lies south-east.
        #expect((20...50).contains(home.spokes[0].bearing))
        #expect((120...150).contains(home.spokes[1].bearing))
        #expect((8_900...9_000).contains(home.spokes[0].distanceKm))
    }

    @Test func yearsWithNothingFlown() {
        #expect(YearInReview.make(Self.year2025, year: 2023, now: Self.in2026) == nil)
        #expect(YearInReview.make([], year: 2025, now: Self.in2026) == nil)
        let canceled = Self.year2025.filter { $0.status == .canceled }
        #expect(YearInReview.make(canceled, year: 2025, now: Self.in2026) == nil)
        #expect(YearInReview.years(canceled).isEmpty)
        #expect(YearInReview.years(Self.year2025 + Self.year2024) == [2025, 2024])
    }

    @Test func words() {
        #expect(YearInReviewFacts.title(2026) == "Your 2026 Passport")
        #expect(YearInReviewFacts.owner("Ada Lovelace", year: 2026) == "Ada Lovelace's 2026 Passport")
        #expect(YearInReviewFacts.owner("  ", year: 2026) == "Your 2026 Passport")
        #expect(YearInReviewFacts.heading(2026) == "2026 SOMA FLIGHT PASSPORT")
        #expect(YearInReviewFacts.heading(nil) == "ALL-TIME SOMA FLIGHT PASSPORT")
        #expect(YearInReviewFacts.worldLine(1.6).hasPrefix("1.6 times around the Earth"))
        #expect(YearInReviewFacts.worldLine(0.3).hasPrefix("0.3 of the way"))
        #expect(YearInReviewFacts.entry(year: 2025, soFar: true) == "2025 So Far")
        #expect(BookletPage.ratio(16.57) == "17" && BookletPage.ratio(7.02) == "7" && BookletPage.ratio(2.44) == "2.4")
    }
}

/// The year's passport as an object: how it lies, how it turns, what its drawings measure and what leaves it.
@MainActor @Suite struct YearPassportTests {
    // MARK: Turning

    /// Closed, then on its side for the spread, upright for the pages, on its side again to close the year.
    @Test func theBookletLiesOnItsSideForTheSpreads() {
        let poses = BookletMotion.poses(last: 7)
        #expect(poses.count == 8)
        #expect(poses.map(\.turn) == [0, 90, 0, 0, 0, 0, 0, 90])
        #expect(poses[1].x == 0 && poses[7].x == 0, "a spread sits in the middle, its fold on the axis")
        #expect(poses[7].scale < poses[1].scale)
        let half = BookletMotion.pose(0.5, last: 7)
        #expect(half.turn == 45 && half.x == poses[0].x / 2)
        #expect(BookletMotion.pose(-0.1, last: 7) == poses[0] && BookletMotion.pose(9, last: 7) == poses[7])
    }

    @Test func aDragTurnsOnePageAtMost() {
        #expect(BookletMotion.position(from: 1, translation: -175, width: 350, last: 7) == 1.5)
        #expect(BookletMotion.position(from: 1, translation: -900, width: 350, last: 7) == 2)
        let before = BookletMotion.position(from: 0, translation: 350, width: 350, last: 7)
        #expect(before < 0 && before > -0.12, "it resists before the cover")
        #expect(BookletMotion.target(from: 2, predicted: -300, width: 350, last: 7) == 3)
        #expect(BookletMotion.target(from: 2, predicted: -60, width: 350, last: 7) == 2)
        #expect(BookletMotion.target(from: 2, predicted: 260, width: 350, last: 7) == 1)
        #expect(BookletMotion.target(from: 0, predicted: 500, width: 350, last: 7) == 0)
        #expect(BookletMotion.target(from: 7, predicted: -500, width: 350, last: 7) == 7)
    }

    // MARK: Drawings

    /// Both lines are on one scale: the longest is `ratio` times the shortest, and never leaves the page.
    @Test func theLinesKeepTheirRatio() {
        for ratio in [1.2, 3, 7, 29, 90] {
            let l = StretchSnake.lengths(ratio, row: 260, page: 2_000)
            #expect(abs(Double(l.long / l.short) - ratio) < 0.001)
            #expect(l.long <= 2_000.001 && l.short <= 260)
        }
        #expect(StretchSnake.lengths(3, row: 260, page: 2_000).short == 260)
    }

    @Test func thePanesAreAsLargeAsTheirShare() {
        let rows = [4, 2, 2, 1, 1].enumerated().map { YearInReview.AirlineCount(code: "A\($0.offset)", flights: $0.element) }
        let frame = CGRect(x: 0, y: 0, width: 320, height: 250)
        let panes = AirlineBlocks.panes(rows, in: frame)
        #expect(panes.count == 5)
        for p in panes {
            #expect(abs(p.rect.width * p.rect.height / (320 * 250) - CGFloat(p.flights) / 10) < 0.001)
            #expect(frame.insetBy(dx: -0.01, dy: -0.01).contains(p.rect))
        }
        // Past seven, the rest share one pane and no flight is lost.
        let many = (0..<12).map { YearInReview.AirlineCount(code: "B\($0)", flights: 2) }
        let grouped = AirlineBlocks.panes(many, in: frame)
        #expect(grouped.count == 8 && grouped.filter { $0.code == nil }.count == 1)
        #expect(grouped.reduce(0) { $0 + $1.flights } == 24)
    }

    /// London and Paris lie the same way from San Francisco: their codes do not print over each other.
    @Test func compassNamesDoNotOverlap() {
        let home = YearInReview.Home(icao: "KSFO", flights: 4, spokes: [
            .init(icao: "LFPG", flights: 2, bearing: 34, distanceKm: 8_960), .init(icao: "EGLL", flights: 2, bearing: 33, distanceKm: 8_620),
        ])
        let tags = HomeCompass.tags(home, centre: CGPoint(x: 160, y: 160), radius: 130)
        let a = tags["LFPG"]!, b = tags["EGLL"]!
        #expect(abs(a.x - b.x) > 40 || abs(a.y - b.y) > 13)
    }

    @Test func theRingShowsWhatIsLeftOfTheLastLap() {
        #expect(abs(LapsGlobe.rest(1.6) - 0.6) < 0.0001)
        #expect(LapsGlobe.rest(2) > 0)
    }

    // MARK: Finding it

    @Test func myFlightsOffersItInItsSeason() {
        func at(_ s: String) -> Date { try! Date(s + "T12:00:00Z", strategy: .iso8601) }
        #expect(YearPassportSeason.year(at: at("2026-12-22")) == 2026)
        #expect(YearPassportSeason.year(at: at("2027-01-15")) == 2026)
        #expect(YearPassportSeason.year(at: at("2027-02-15")) == nil)
        #expect(YearPassportSeason.year(at: at("2026-11-15")) == nil)
    }

    @Test func aYearIsAPageOfItsOwn() {
        #expect(FullPage(rawValue: "yearPassport-2025") == .yearPassport(2025))
        #expect(FullPage.yearPassport(2025).id == "yearPassport-2025")
        #expect(FullPage(rawValue: "delays") == .delays)
        #expect(FullPage(rawValue: "yearPassport-") == nil && FullPage(rawValue: "nope") == nil)
    }

    @Test func pastFlightsAnswerASearch() {
        let f = YearInReviewTests.leg("KSFO", "LFPG", day: 0, km: 8_950)
        let airport = PassportStore.bundledAirports
        for hit in ["", "paris", "sfo", "AF 84", "af84", "2025", "san cdg", "a359"] { #expect(TravelFacts.matches(f, hit, airport: airport), "\(hit)") }
        for miss in ["tokyo", "paris 2024", "UA"] { #expect(!TravelFacts.matches(f, miss, airport: airport), "\(miss)") }
    }

    // MARK: Sharing it

    /// A story is 1080 x 1920, a card 1080 x 1350; a sticker has no ground around the passport.
    @Test func everyImageRendersAtItsSize() throws {
        let r = try #require(YearInReview.make(YearInReviewTests.year2025, year: 2025, now: YearInReviewTests.in2026, timeZone: .gmt))
        let items: [PassportShareItem] = [.spread] + r.pages.map(PassportShareItem.page)
        for item in items {
            let image = PassportImage(item: item, format: .story, backdrop: .violet, review: r, unit: .km, traveller: Traveller(name: "Ada"))
            let cg = try #require(image.cgImage(), "\(item)")
            #expect(cg.width == 1_080 && cg.height == 1_920, "\(item)")
            #expect(try image.png().count > 10_000)
        }
        let card = PassportImage(item: .spread, format: .card, backdrop: .map, review: r, unit: .km, traveller: Traveller())
        #expect(card.cgImage()?.height == 1_350)
        let sticker = try #require(PassportImage(item: .spread, format: .sticker, backdrop: .none, review: r, unit: .km, traveller: Traveller()).cgImage())
        #expect(sticker.alphaInfo != .none && sticker.width == 960)
        #expect(card.fileName == "Soma Flight Passport 2025 spread.png")
    }
}
