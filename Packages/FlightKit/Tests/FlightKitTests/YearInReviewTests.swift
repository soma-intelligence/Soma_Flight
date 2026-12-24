import AVFoundation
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
                   aircraftType: "A359", distanceKm: km, blockMinutes: block, status: status, originTz: "UTC",
                   arrivalDelayMinutes: status == .completed ? 0 : nil)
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
        #expect(r.pages == YearInReview.Page.allCases.filter { $0 != .moments }, "the photos are the screen's to add")
        #expect(r.pages(photos: true).last == .moments)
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

    /// Flights whose times nobody knows make no "In the air" page: it would say 0 minutes.
    @Test func noPageForAnUnknownFlightTime() throws {
        var flights = Self.year2025
        #expect(try review(flights).pages.contains(.time))
        for i in flights.indices { flights[i].blockMinutes = nil }
        #expect(try !review(flights).pages.contains(.time))
    }

    // MARK: Countries

    /// The way in wins over the way out, in the order the countries were earned.
    @Test func aStampPerCountry() throws {
        let r = try review(Self.year2025)
        #expect(r.stamps.map(\.country) == ["US", "FR"])
        let us = r.stamps[0], fr = r.stamps[1]
        #expect(us.isArrival && us.icao == "KSFO", "stamped on the way back, not on the way out")
        // Eleven hours later, on Paris time.
        #expect(fr.isArrival && fr.icao == "LFPG" && fr.day == DateComponents(year: 2025, month: 3, day: 10))
        #expect(us.day == DateComponents(year: 2025, month: 3, day: 20))
        #expect(r.newCountries == 0, "with no earlier year, nothing is said to be new")
        // A country only left has the stamp of the way out.
        let out = try review([Self.year2025[0]])
        #expect(out.stamps.map(\.isArrival) == [false, true])
    }

    @Test func newCountriesAreThoseOfNoEarlierYear() throws {
        let r = try review(Self.year2025 + Self.year2024)
        #expect(r.stamps.map(\.isNew) == [false, true])
        #expect(r.newCountries == 1 && YearInReviewFacts.newCountries(1) == "1 for the first time")
        #expect(YearInReviewFacts.newCountries(0) == nil)
        #expect(YearInReviewFacts.stampDate(DateComponents(year: 2026, month: 3, day: 4)) == "04 MAR 2026")
    }

    // MARK: Days

    @Test func theDiaryLightsTheDaysFlown() throws {
        let twice = Self.leg("KLAX", "KSFO", day: 40.2, airline: "UAL", ident: "UA2", km: 540)
        let d = try review(Self.year2025 + [twice]).diary
        #expect(d.rows.count == 12 && d.rows.map(\.flights.count) == [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
        #expect(d.rows[2].flights[9] == 1 && d.rows[2].flights[19] == 1, "10 and 20 March")
        #expect(d.rows[3].flights[18] == 2, "two flights on 19 April")
        #expect(d.days == 3, "a day counts once")
        #expect(d.busiest == nil, "March and April share the lead: neither is named")
        #expect(try review(Self.year2025).diary.busiest == 3)
        #expect(YearInReviewFacts.busiestLine(try review(Self.year2025).diary, year: 2025) == "March was your busiest month.")
        #expect(YearInReview.make([Self.leg("KSFO", "KLAX", day: -400, km: 540)], year: 2024, now: Self.in2026)?.diary.rows[1].flights.count == 29, "a leap year")
    }

    @Test func theWholeHistory() throws {
        let r = try #require(YearInReview.make(Self.year2025 + Self.year2024, year: nil, now: Self.in2026, timeZone: .gmt))
        #expect(r.year == nil && r.flights == 4 && r.previous == nil && !r.isSoFar)
        #expect(r.diary.rows.map(\.label) == [2024, 2025] && r.diary.rows.allSatisfy { $0.flights.count == 12 })
        #expect(r.diary.rows[1].flights[2] == 2 && r.diary.busiest == 2025)
        #expect(YearInReviewFacts.busiestLine(r.diary, year: nil) == "2025 was your busiest year.")
        #expect(YearInReviewFacts.title(nil) == "Your Passport" && YearInReviewFacts.owner("Ada", year: nil) == "Ada's Passport")
        #expect(YearInReviewFacts.mark(nil, years: [2026, 2019]) == "2019 - 2026" && YearInReviewFacts.mark(nil, years: [2026]) == "2026")
        #expect(YearInReviewFacts.fileName("film", year: nil, type: "mp4") == "Soma Flight Passport All-Time film.mp4")
    }

    // MARK: Aircraft and delays

    @Test func theTypesAndTheTailThatCameBack() throws {
        var flights = Self.year2025
        flights[0].registration = "F-HTYA"; flights[1].registration = "F-HTYA"; flights[2].aircraftType = "B738"
        let r = try review(flights)
        #expect(r.types.map(\.icao) == ["A359", "B738"] && r.types.map(\.flights) == [2, 1])
        // Each picture wears the livery of an airline that flew the type.
        #expect(r.types.allSatisfy { type in type.airline != nil && r.airlines.contains { $0.code == type.airline } })
        #expect(r.tail == .init(registration: "F-HTYA", flights: 2))
        #expect(try review(Self.year2025).tail == nil)
        for i in flights.indices { flights[i].aircraftType = nil }
        #expect(try !review(flights).pages.contains(.aircraft), "no type known, no page")
    }

    @Test func theTimeLostAgreesWithTheDelayReport() throws {
        var flights = Self.year2025
        for (i, m) in [47, -12, 9].enumerated() { flights[i].arrivalDelayMinutes = m }
        let p = try #require(try review(flights).punctuality)
        #expect(p.arrivals == [47, -12, 9] && p.onTime == 2 && p.lostMinutes == 56)
        #expect(p.lostMinutes == DelayReport.compute(flights, year: 2025).lostMinutes)
        #expect(p.worstMinutes == 47 && p.worst?.destinationIcao == "LFPG")
        #expect(YearInReviewFacts.onTime(p) == "2 of 3 on time")
        #expect(YearInReviewFacts.worstLine(p) { $0 } == "The latest: KSFO to LFPG, 47m behind.")
        // Imported with no arrival time: nothing is known, so nothing is said.
        for i in flights.indices { flights[i].arrivalDelayMinutes = nil; flights[i].source = .import }
        #expect(try !review(flights).pages.contains(.delays))
    }

    @Test func aYearIsOverInItsSeason() {
        func at(_ s: String) -> Date { try! Date(s + "T12:00:00Z", strategy: .iso8601) }
        #expect(YearInReviewFacts.closing(2026, now: at("2026-06-22")) == "That's your 2026 so far")
        #expect(YearInReviewFacts.closing(2026, now: at("2026-12-22")) == "That was your 2026")
        #expect(YearInReviewFacts.closing(2024, now: at("2026-06-22")) == "That was your 2024")
        #expect(YearInReviewFacts.closing(nil, now: at("2026-06-22")) == "That's every flight so far")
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

    /// Every stamp has its place, whatever the number of countries.
    @Test func theStampsFitTheirGrid() {
        for n in 1...StampSheet.limit { let g = StampSheet.grid(n); #expect(g.columns * g.rows >= n, "\(n)") }
        #expect(StampSheet.seed("FR") == StampSheet.seed("FR") && StampSheet.seed("FR") != StampSheet.seed("US"))
    }

    @Test func theProfilesShareOneScaleAndFit() {
        let box = CGSize(width: 320, height: 300)
        let sizes = [CGSize(width: 73.9, height: 16), CGSize(width: 37.6, height: 10), CGSize(width: 27, height: 7)]
        let s = FleetProfiles.scale(sizes, in: box, gap: 10)
        #expect(73.9 * s <= 320.001 && sizes.reduce(0) { $0 + $1.height } * s + 20 <= 300.001)
        #expect(FleetProfiles.scale([], in: box, gap: 10) == 0)
    }

    @Test func theBarsKeepAScaleEvenOnAPerfectYear() {
        #expect(ArrivalBars.reach([-3, 0, 4]) == (30, 10))
        #expect(ArrivalBars.reach([190, -25]) == (190, 25))
    }

    // MARK: The film

    /// It opens on the cover, stops on every page, ends on the spread, and never goes back.
    @Test func theFilmTurnsEveryPage() {
        let script = FilmScript(last: 12)
        #expect(script.position(at: 0) == 0 && script.position(at: FilmScript.cover) == 0)
        #expect(script.position(at: script.duration) == 12)
        let shown = (0..<script.frames).map { script.position(at: Double($0) / Double(FilmScript.fps)) }
        #expect(zip(shown, shown.dropFirst()).allSatisfy { $0 <= $1 })
        for page in 1...11 { #expect(shown.count { $0 == Double(page) } >= 30, "page \(page) stays a second") }
        #expect(script.duration < 60, "a story lasts a minute at most")
        #expect(FilmScript(last: 0).position(at: 5) == 0)
    }

    /// Flat, a leaf is a rectangle from its spine; half way it stands on it, nearer and so larger; over, it is the
    /// same rectangle on the other side.
    @Test func theFilmLaysALeafAsTheScreenDoes() {
        let pose = BookletMotion.Pose(turn: 0, scale: 1, x: 0, y: 0)
        func at(_ x: Double, _ y: Double, _ turn: Double) -> CGPoint { FilmGeometry.project(CGPoint(x: x, y: y), turn: turn, pose: pose, k: 1) }
        #expect(at(372, 277, 0) == CGPoint(x: 372, y: 277))
        #expect(abs(at(372, 277, 1).x + 372) < 0.001 && abs(at(372, 277, 1).y - 277) < 0.001)
        #expect(abs(at(372, 277, 0.5).x) < 0.001 && at(372, 277, 0.5).y > 277 * 1.3)
        #expect(at(0, 277, 0.4) == CGPoint(x: 0, y: 277), "the spine does not move")
        let side = FilmGeometry.project(CGPoint(x: 100, y: 0), turn: 0, pose: .init(turn: 90, scale: 0.5, x: 0, y: 20), k: 2)
        #expect(abs(side.x) < 0.001 && abs(side.y - 140) < 0.001, "on its side, the page hangs under the spine")
    }

    @Test func theFilmIsWritten() async throws {
        let r = try #require(YearInReview.make(YearInReviewTests.year2025, year: 2025, now: YearInReviewTests.in2026, timeZone: .gmt))
        let film = PassportFilm(content: BookletContent(review: r, mark: "2025"), backdrop: .light, unit: .km, traveller: Traveller(name: "Ada"), scale: 0.5)
        let url = try await FilmDesk().file(for: film)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(url.lastPathComponent == "Soma Flight Passport 2025 film.mp4")
        let asset = AVURLAsset(url: url), track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: 180, height: 320))
        #expect(abs(try await asset.load(.duration).seconds - film.script.duration) < 0.1)
    }

    @Test func theBookletPrintsAPagePerLeaf() throws {
        let r = try #require(YearInReview.make(YearInReviewTests.year2025, year: 2025, now: YearInReviewTests.in2026, timeZone: .gmt))
        let book = PassportBook(content: BookletContent(review: r, mark: "2025"), unit: .km, traveller: Traveller(name: "Ada"))
        let pdf = try #require(CGDataProvider(data: try book.pdf() as CFData).flatMap(CGPDFDocument.init))
        #expect(pdf.numberOfPages == r.pages.count + 2)
        #expect(pdf.page(at: 1)?.getBoxRect(.mediaBox).size == Booklet.leaf)
        #expect(pdf.page(at: 2)?.getBoxRect(.mediaBox).size == CGSize(width: 555, height: 744))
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
        #expect(FullPage(rawValue: "yearPassport-all") == .yearPassport(nil) && FullPage.yearPassport(nil).id == "yearPassport-all")
        #expect(FullPage(rawValue: "delays") == .delays)
        #expect(FullPage(rawValue: "yearPassport-") == nil && FullPage(rawValue: "nope") == nil)
    }

    /// "Open my passport": the tab at once, the year's passport when the history is there, once per request.
    @Test @MainActor func thePassportOpensFromALink() async throws {
        #expect(FlightLink.isPassport(FlightLink.passportURL))
        #expect(!FlightLink.isPassport(FlightLink.searchURL(query: "passport")) && !FlightLink.isPassport(FlightLink.url(for: UUID())))
        let home = HomeModel(env: try await AppEnvironment.fake())
        home.openRequestedPassport()
        #expect(home.tab != .passport && home.fullPage == nil, "nobody asked")
        home.passportRequested = true
        home.openRequestedPassport()
        #expect(home.tab == .passport && home.fullPage == nil && home.passportRequested, "it waits for the history")
        await home.passport.load()
        let latest = try #require(home.passport.years.first)
        home.openRequestedPassport(now: YearInReviewTests.in2026)
        #expect(home.fullPage == .yearPassport(latest) && !home.passportRequested)
        // In January the year just over is the one to look back on.
        let past = try #require(home.passport.years.dropFirst().first)
        home.passportRequested = true
        home.openRequestedPassport(now: try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: past + 1, month: 1, day: 12))))
        #expect(home.fullPage == .yearPassport(past))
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
