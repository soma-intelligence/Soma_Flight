#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import FlightKit

/// The year's booklet on the fake history, rendered to docs/screens/screens: every page
/// (`year-book-<page>.png`), the covers (`year-book-shelf-<look>.png`) and the full cover.
///
///     SNAPSHOTS=1 swift test --package-path Packages/FlightKit --filter yearBookPages
extension ComponentSnapshotTests {
    @Test func yearBookPages() async throws {
        let flights = FakeSeed.load("past_flights", as: [PastFlight].self)
        let review = try #require(YearInReview.make(flights, year: 2025, now: PreviewData.now))
        for card in review.cards {
            try render("year-book-\(card.rawValue)", to: Self.screensDir) {
                YearInReviewCard(card: card, review: review, unit: .km, forSharing: false)
            }
        }
        let covers = YearCover.all(flights)
        for light in [true, false] {
            try render("year-book-shelf-\(light ? "light" : "dark")", to: Self.screensDir, light: light) {
                HStack(spacing: 12) {
                    ForEach(covers.prefix(4)) { YearBookCover(cover: $0, lookup: PreviewData.airport, width: 86) }
                }
                .padding(16)
            }
        }
        let cover = try #require(covers.first { $0.year == 2025 })
        try render("year-book-cover", to: Self.screensDir) {
            YearBookCover(cover: cover, lookup: PreviewData.airport, width: 340).padding(20)
        }
    }
}
#endif
