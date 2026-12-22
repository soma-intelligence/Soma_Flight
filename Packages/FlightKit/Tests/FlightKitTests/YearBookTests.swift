import CoreGraphics
import Foundation
import Testing
@testable import FlightKit

/// The year's booklet: which page a drag ends on, how far a page has turned, and the lines of its cover.
@Suite struct YearBookTests {
    // MARK: Turning

    @Test func aDragTurnsOnePageAtMost() {
        // Past half a page, or thrown: the next page. Less, and slow: back flat.
        #expect(PageTurning.target(from: 2, translation: -200, predicted: -200, width: 350, last: 6) == 3)
        #expect(PageTurning.target(from: 2, translation: -40, predicted: -300, width: 350, last: 6) == 3)
        #expect(PageTurning.target(from: 2, translation: -40, predicted: -60, width: 350, last: 6) == 2)
        #expect(PageTurning.target(from: 2, translation: 200, predicted: 260, width: 350, last: 6) == 1)
        #expect(PageTurning.target(from: 2, translation: -340, predicted: -2_000, width: 350, last: 6) == 3)
        // Thrown back the other way before letting go: the page falls back.
        #expect(PageTurning.target(from: 2, translation: -120, predicted: 90, width: 350, last: 6) == 2)
    }

    @Test func theBookHasTwoEnds() {
        #expect(PageTurning.target(from: 0, translation: 300, predicted: 500, width: 350, last: 6) == 0)
        #expect(PageTurning.target(from: 6, translation: -300, predicted: -500, width: 350, last: 6) == 6)
    }

    @Test func thePageFollowsTheFinger() {
        #expect(PageTurning.position(from: 1, translation: 0, width: 350, last: 6) == 1)
        #expect(PageTurning.position(from: 1, translation: -175, width: 350, last: 6) == 1.5)
        #expect(PageTurning.position(from: 1, translation: 175, width: 350, last: 6) == 0.5)
        #expect(PageTurning.position(from: 1, translation: -900, width: 350, last: 6) == 2, "one page per drag")
        // Past an end it resists, and never lifts more than a corner.
        let before = PageTurning.position(from: 0, translation: 350, width: 350, last: 6)
        #expect(before < 0 && before > -0.15)
        let after = PageTurning.position(from: 6, translation: -350, width: 350, last: 6)
        #expect(after > 6 && after < 6.15)
    }

    // MARK: The cover's lines

    private let sfo = CGPoint(x: -122.4, y: 37.6), cdg = CGPoint(x: 2.5, y: 49.0), hnd = CGPoint(x: 139.8, y: 35.6)

    @Test func theSignatureFitsItsFrame() {
        let frame = CGRect(x: 0, y: 0, width: 260, height: 200)
        let path = RouteSignature.path([(sfo, cdg), (sfo, hnd)], in: frame)
        #expect(!path.isEmpty)
        #expect(frame.insetBy(dx: -0.5, dy: -0.5).contains(path.boundingRect))
        // One short hop still draws a line across the cover, not a dot.
        let hop = RouteSignature.path([(sfo, CGPoint(x: -118.4, y: 33.9))], in: frame)
        #expect(hop.boundingRect.width > 60 || hop.boundingRect.height > 60)
        #expect(RouteSignature.path([], in: frame).isEmpty)
    }

    /// Tokyo is west of San Francisco by the Pacific: its line does not cross the whole cover.
    @Test func theSignatureTakesTheShortWayRound() {
        let points = RouteSignature.unwrapped([(sfo, hnd)])
        #expect(points[0].0.x == sfo.x)
        #expect(abs(points[0].1.x - (hnd.x - 360)) < 0.001)
    }

    // MARK: Opening it

    @Test func aYearIsAPageOfItsOwn() {
        #expect(FullPage(rawValue: "yearBook-2025") == .yearBook(2025))
        #expect(FullPage.yearBook(2025).id == "yearBook-2025")
        #expect(FullPage(rawValue: "delays") == .delays && FullPage(rawValue: "aircraftStats") == .aircraftStats)
        #expect(FullPage(rawValue: "yearBook-") == nil && FullPage(rawValue: "nope") == nil)
        #expect(FullPage.yearBook(2025) != .yearBook(2024), "each cover zooms into its own book")
    }

    @MainActor @Test func theStoreKeepsTheShelf() async {
        let store = PassportStore(history: FakeHistoryService())
        await store.load()
        #expect(store.covers.map(\.year) == store.years)
        #expect(store.covers.allSatisfy { !$0.routes.isEmpty })
        store.year = store.years.last
        #expect(store.covers.map(\.year) == store.years, "the shelf does not follow the chosen year")
    }
}
