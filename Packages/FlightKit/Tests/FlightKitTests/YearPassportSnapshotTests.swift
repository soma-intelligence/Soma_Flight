#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import FlightKit

/// The year's passport on the fake history, rendered to docs/screens/screens/year-passport-<part>.png: the
/// cover, the spread, every page, the whole history's days and stamps, the banner and a story. The photos are
/// drawn here: colours, no one's pictures.
///
///     SNAPSHOTS=1 swift test --package-path Packages/FlightKit --filter yearPassportParts
extension ComponentSnapshotTests {
    @Test func yearPassportParts() async throws {
        let flights = FakeSeed.load("past_flights", as: [PastFlight].self)
        let review = try #require(YearInReview.make(flights, year: 2025, now: PreviewData.now))
        let traveller = Traveller(name: "Ada Lovelace")
        await FleetProfiles.preload(review.types, reference: .bundled(), service: BundledSideViews(over: FakeBrandAssetService()))
        try render("year-passport-cover", to: Self.screensDir) { BookletCover(mark: "2025").padding(20) }
        try render("year-passport-spread", to: Self.screensDir) {
            BookletSpread(review: review, unit: .km, lookup: PreviewData.airport).environment(\.traveller, traveller)
                .scaleEffect(0.68).frame(width: 378, height: 506)
        }
        let photos = Self.photos(4)
        for page in review.pages(photos: true) {
            try render("year-passport-\(page.rawValue)", to: Self.screensDir) {
                BookletPage(page: page, review: review, unit: .km, lookup: PreviewData.airport).environment(\.bookletPhotos, photos)
            }
        }
        let all = try #require(YearInReview.make(flights, year: nil, now: PreviewData.now))
        for page in [YearInReview.Page.time, .stamps] {
            try render("year-passport-all-\(page.rawValue)", to: Self.screensDir) {
                BookletPage(page: page, review: all, unit: .km, lookup: PreviewData.airport)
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

    /// Stand-ins for journal photos: a sky over a field, a different hour for each.
    static func photos(_ n: Int) -> [BookletPhoto] {
        let cities = ["RJTT", "LFPG", "KSFO", "EGLL"]
        return (0..<n).compactMap { i in
            let h = Double(i) * 0.13
            let renderer = ImageRenderer(content: VStack(spacing: 0) {
                LinearGradient(colors: [Color(hue: 0.58 - h, saturation: 0.6, brightness: 0.8), Color(hue: 0.09 + h, saturation: 0.35, brightness: 1)], startPoint: .top, endPoint: .bottom)
                Color(hue: 0.33 - h, saturation: 0.4, brightness: 0.4).frame(height: 90)
            }.frame(width: 300, height: 300))
            return renderer.cgImage.map {
                BookletPhoto(id: UUID(), image: $0, icao: cities[i % 4], day: DateComponents(year: 2025, month: 3 + i * 2, day: 9 + i))
            }
        }
    }

    /// The film and the PDF of the same passport, written to `FILM_DIR` to be looked at.
    ///
    ///     FILM_DIR=/some/folder swift test --package-path Packages/FlightKit --filter yearPassportFilm
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FILM_DIR"] != nil)) func yearPassportFilm() async throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["FILM_DIR"]))
        let flights = FakeSeed.load("past_flights", as: [PastFlight].self)
        let review = try #require(YearInReview.make(flights, year: 2025, now: PreviewData.now))
        let content = BookletContent(review: review, mark: "2025", photos: Self.photos(3)), traveller = Traveller(name: "Ada Lovelace")
        let began = Date.now
        try await PassportFilm(content: content, backdrop: .violet, unit: .km, traveller: traveller).write(to: folder.appending(path: "film.mp4"))
        print("film: \(Date.now.timeIntervalSince(began)) s")
        try PassportBook(content: content, unit: .km, traveller: traveller).pdf().write(to: folder.appending(path: "booklet.pdf"))
    }
}
#endif
