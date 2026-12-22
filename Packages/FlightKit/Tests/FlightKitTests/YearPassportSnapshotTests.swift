#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import FlightKit

/// The year's passport on the fake history, rendered to docs/screens/screens/year-passport-<part>.png: the
/// cover, the spread, every page, the banner and a story.
///
///     SNAPSHOTS=1 swift test --package-path Packages/FlightKit --filter yearPassportParts
extension ComponentSnapshotTests {
    @Test func yearPassportParts() async throws {
        let flights = FakeSeed.load("past_flights", as: [PastFlight].self)
        let review = try #require(YearInReview.make(flights, year: 2025, now: PreviewData.now))
        let traveller = Traveller(name: "Ada Lovelace")
        try render("year-passport-cover", to: Self.screensDir) { BookletCover(year: 2025).padding(20) }
        try render("year-passport-spread", to: Self.screensDir) {
            BookletSpread(review: review, unit: .km, lookup: PreviewData.airport).environment(\.traveller, traveller)
                .scaleEffect(0.68).frame(width: 378, height: 506)
        }
        for page in review.pages {
            try render("year-passport-\(page.rawValue)", to: Self.screensDir) {
                BookletPage(page: page, review: review, unit: .km, lookup: PreviewData.airport)
            }
        }
        for light in [true, false] {
            try render("year-passport-banner-\(light ? "light" : "dark")", to: Self.screensDir, light: light) {
                YearPassportBanner(year: 2026, isNew: true) {}.padding(16)
            }
        }
        try render("year-passport-story", to: Self.screensDir) {
            PassportShareImage(item: .spread, format: .story, backdrop: .violet, review: review, unit: .km, lookup: PreviewData.airport)
                .environment(\.traveller, traveller)
        }
    }
}
#endif
