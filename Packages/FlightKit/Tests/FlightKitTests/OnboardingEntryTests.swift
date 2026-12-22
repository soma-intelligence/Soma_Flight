import CoreLocation
import Foundation
import Testing
@testable import FlightKit

/// The onboarding's home airport field and the arc its first screen draws.
@Suite struct OnboardingEntryTests {
    private let directory = AirportDirectory.bundled()

    private func codes(_ query: String, timeZone: String = "America/Los_Angeles") -> [String?] {
        HomeAirportStep.suggestions(for: query, lookup: directory.lookup, timeZone: timeZone).map(\.iata)
    }

    @Test func nothingTypedOffersTheAirportsNearTheDevice() {
        #expect(codes("") == ["SFO", "SJC", "OAK"])
        #expect(codes("  ", timeZone: "Europe/Paris").first == "CDG")
    }

    @Test func accentsCodesAndTyposFindTheAirport() {
        #expect(codes("zurich").first == "ZRH")
        #expect(codes("Zürich ").first == "ZRH")
        #expect(codes("cdg").first == "CDG")
        #expect(codes("zurih").contains("ZRH"))
        #expect(codes("qqqqqqqq").isEmpty)
    }

    @Test func thePiecesFlownStayPutAndEndAtThePlane() throws {
        let demo = try #require(OnboardingDemo.load(lookup: directory.lookup))
        #expect(demo.flown(at: 0, parked: false).isEmpty)
        let early = demo.flown(at: 0.3, parked: false), late = demo.flown(at: 0.6, parked: true)
        for (a, b) in zip(early, late) { #expect(a.map(\.latitude) == b.map(\.latitude)) }
        for (a, b) in zip(late, late.dropFirst()) { #expect(a.last?.longitude == b.first?.longitude) }
        let end = try #require(late.last?.last), plane = demo.position(at: 0.6)
        #expect(end.latitude == plane.latitude && end.longitude == plane.longitude)
        #expect(demo.flown(at: 1, parked: true).count == demo.path.count - 1)
    }

    @Test func theGlobeNeverSwaysAwayFromTheRoute() {
        #expect(OnboardingGlobe.sway(at: 0) == 0)
        for s in stride(from: 0.0, through: 3600, by: 7) { #expect(abs(OnboardingGlobe.sway(at: s)) <= 12) }
    }
}
