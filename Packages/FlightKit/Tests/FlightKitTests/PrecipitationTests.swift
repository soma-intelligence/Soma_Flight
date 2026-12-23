import CoreLocation
import Foundation
import MapKit
import Testing
@testable import FlightKit

/// The globe's rain layer: the picture's colours read back as rates, outlines around the wet areas, one hour at a time.
@Suite struct PrecipitationTests {
    private static let noon = Date(timeIntervalSince1970: 1_798_027_200)

    /// A 720 x 360 grid, wet at `step` where `wet` says so (longitude, latitude).
    private func grid(_ step: UInt8, wet: (Double, Double) -> Bool) -> PrecipitationGrid {
        var steps = [UInt8](repeating: 0, count: 720 * 360)
        for y in 0..<360 { for x in 0..<720 where wet((Double(x) + 0.5) / 2 - 180, 90 - (Double(y) + 0.5) / 2) { steps[y * 720 + x] = step } }
        return PrecipitationGrid(width: 720, height: 360, steps: steps, validAt: Self.noon)
    }

    @Test func theRequestAsksForTheHourAndNothingAboutTheUser() {
        let url = GeoMetPrecipitationService.url(at: Self.noon.addingTimeInterval(2_000)).absoluteString
        #expect(url.contains("time=2026-12-23T12:00:00Z"))
        #expect(url.contains("bbox=-90,-180,90,180"), "always the whole Earth, never where the flights are")
    }

    @Test func aStormIsOneAreaPerLevelInTheRightPlace() throws {
        let map = PrecipitationMap(grid(7) { abs($0 + 30) < 10 && abs($1 - 50) < 5 })
        #expect(map.areas.map(\.level) == [.light, .steady, .heavy])
        for area in map.areas {
            let region = MKCoordinateRegion(area.polygon.boundingMapRect)
            #expect(abs(region.center.longitude + 30) < 0.5)
            #expect(abs(region.center.latitude - 50) < 1)
            #expect(abs(region.span.longitudeDelta - 20) < 1.5)
        }
    }

    @Test func drizzleAndSpecksAreLeftOut() {
        #expect(PrecipitationMap(grid(3) { abs($0) < 20 && abs($1) < 20 }).areas.isEmpty)
        #expect(PrecipitationMap(grid(5) { abs($0) < 0.5 && abs($1) < 0.5 }).areas.isEmpty)
    }

    @Test func theDryEyeOfAStormStaysOpen() {
        let map = PrecipitationMap(grid(4) { let r = hypot($0 - 40, $1); return r > 5 && r < 12 })
        #expect(map.areas.count == 1)
        #expect(map.areas.first?.polygon.interiorPolygons?.count == 1)
    }

    @Test func twoCellsTouchingAtACornerStillClose() {
        let map = PrecipitationMap(grid(5) { ($0 > 0 && $0 < 8 && $1 > 0 && $1 < 8) || ($0 > -8 && $0 < 0 && $1 > -8 && $1 < 0) })
        #expect(!map.areas.isEmpty)
        #expect(map.areas.allSatisfy { $0.polygon.pointCount > 8 })
    }

    private actor Service: PrecipitationService {
        var calls = 0
        var fails: Bool
        init(fails: Bool = false) { self.fails = fails }
        func precipitation(at date: Date) async throws -> PrecipitationGrid {
            calls += 1
            if fails { throw URLError(.notConnectedToInternet) }
            return try await FakePrecipitationService().precipitation(at: date)
        }
    }

    @Test @MainActor func loadsOncePerHourAndHidesWhenOff() async {
        let service = Service()
        let store = PrecipitationStore(service: service, now: { Self.noon })
        store.toggle()
        #expect(store.isLoading)
        #expect(await store.refresh())
        #expect(await store.refresh())
        #expect(await service.calls == 1)
        #expect(store.shown?.areas.isEmpty == false)
        store.toggle()
        #expect(store.shown == nil)
    }

    @Test @MainActor func aFailureTurnsTheLayerOffAndSaysSo() async {
        let store = PrecipitationStore(service: Service(fails: true), now: { Self.noon })
        store.toggle()
        var said = 0
        await store.run { said += 1 }
        #expect(said == 1)
        #expect(!store.isOn)
    }
}
