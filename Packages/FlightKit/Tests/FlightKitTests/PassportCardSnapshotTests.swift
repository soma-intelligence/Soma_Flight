#if os(macOS)
import SwiftUI
import Testing
@testable import FlightKit

/// The Passport's three cards with their lines, from the fake history, in docs/screens/components.
///
///     SNAPSHOTS=1 swift test --package-path Packages/FlightKit --filter passportCardFacts
extension ComponentSnapshotTests {
    @Test func passportCardFacts() async throws {
        let store = PassportStore(history: FakeHistoryService(), facts: FakeAircraftFactsService())
        await store.load()
        let service = BundledSideViews(over: FakeBrandAssetService())
        await AircraftImage.preload([(airline: store.mostFlownAirline, type: store.mostFlownType)], service: service)
        let reference = ReferenceData.bundled()

        func cards(_ units: DistanceUnit = .km) throws -> some View {
            let most = try #require(store.aircraft.mostFlown)
            return VStack(spacing: 12) {
                PassportCard(stats: store.stats, units: Units(distance: units), facts: PassportCardFacts.passport(
                    store.detail, privateFlights: store.privateFlights, units: units,
                    airport: PassportStore.bundledAirports, airline: { reference.airline($0) }))
                DelaysCard(report: store.delayReport,
                           facts: PassportCardFacts.delays(store.delayReport, airline: { reference.airline($0) }))
                AircraftCard(typeCode: most.icaoType, type: store.mostFlownType, airline: store.mostFlownAirline,
                             count: Int(most.flights), facts: PassportCardFacts.aircraft(store.aircraft, units: units))
            }
            .padding(16)
            .environment(\.brandAssets, service)
        }
        let km = try cards(), miles = try cards(.mi)
        try render("PassportCardFacts") { km }
        try render("PassportCardFacts-miles") { miles }
    }
}
#endif
