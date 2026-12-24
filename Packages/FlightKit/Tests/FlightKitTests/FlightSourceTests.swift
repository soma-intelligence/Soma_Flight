import Foundation
import Testing
@testable import FlightKit

/// Who a flight's data is credited to (FL-43). Avinor asks for its line next to the data.
@MainActor
struct FlightSourceTests {
    private func flight(_ id: String, _ origin: String = "KSFO", _ destination: String = "LFPG") -> Flight {
        Flight(providerId: id, ident: "SK1461", originIcao: origin, destinationIcao: destination, status: .scheduled)
    }

    @Test func onlyAnAeroAPIFlightNamesFlightAware() {
        #expect(FlightSource.name(flight("UAL990-1793500000-schedule-0001p")) == "FlightAware")
        // AeroAPI ids can carry a colon of their own.
        #expect(FlightSource.name(flight("UAL990-1793500000-airline-0123:0")) == "FlightAware")
        for id in ["free:UAL990:KSFO:2026-12-23", "avinor:SAS1461:ENGM:2026-12-23", "aerodatabox:KLM1395:EHAM:2026-12-23",
                   "aviationstack:AFR84:LFPG:2026-10-31", "flightlabs:AFR84:LFPG:2026-10-31"] {
            #expect(FlightSource.name(flight(id)) == nil, "\(id)")
        }
    }

    @Test func avinorIsCreditedOnFreeFlightsTouchingNorway() {
        #expect(FlightSource.creditsAvinor(flight("free:SAS1461:ENGM:2026-12-23", "ENGM", "EKCH")))
        #expect(FlightSource.creditsAvinor(flight("free:SAS1460:EKCH:2026-12-23", "EKCH", "ENGM")))
        #expect(FlightSource.creditsAvinor(flight("avinor:SAS1461:ENGM:2026-12-23", "ENGM", "EKCH")))
        #expect(!FlightSource.creditsAvinor(flight("free:UAL990:KSFO:2026-12-23")))
        #expect(!FlightSource.creditsAvinor(flight("aerodatabox:SAS1461:ENGM:2026-12-23", "ENGM", "EKCH")))
        #expect(!FlightSource.creditsAvinor(flight("SAS1461-1793500000-schedule-0001p", "ENGM", "EKCH")))
    }

    /// The words and the link Avinor's terms ask for.
    @Test func avinorCreditIsWordForWord() {
        #expect(AvinorNotice.text == "Flight data from Avinor")
        #expect(AvinorNotice.url.host() == "www.avinor.no")
    }

    /// The widgets and the watch learn it from the snapshot, which an older app wrote without the field.
    @Test func theSnapshotCarriesTheCredit() throws {
        let oslo = flight("free:SAS1461:ENGM:2026-12-23", "ENGM", "EKCH"), other = flight("free:UAL990:KSFO:2026-12-23")
        let now = Date(timeIntervalSince1970: 1_792_770_120)
        let credited = WidgetFlight.from(oslo, lookup: { _ in nil }, now: now)
        #expect(credited.avinor == true)
        #expect(FlightWidgetDisplay(credited, at: now).spokenSummaryWithCredit.hasSuffix("Flight data from Avinor"))
        let plain = WidgetFlight.from(other, lookup: { _ in nil }, now: now)
        #expect(plain.avinor == nil)
        #expect(!FlightWidgetDisplay(plain, at: now).creditsAvinor)

        let snapshot = WidgetSnapshot(generatedAt: now, flights: [credited, plain])
        #expect(WidgetSnapshot.decode(try snapshot.encoded())?.flights.map(\.avinor) == [true, nil])
        #expect(WatchSnapshot.decode(try WatchSnapshot(flights: snapshot).encoded())?.flights.flights.map(\.avinor) == [true, nil])
        // Gaining the credit redraws the widgets.
        var before = snapshot
        before.flights[0].avinor = nil
        #expect(!before.sameContent(as: snapshot))
        // No key at all, as an older app wrote it.
        #expect(!String(decoding: try before.encoded(), as: UTF8.self).contains("avinor"))
        #expect(WidgetSnapshot.decode(try before.encoded())?.flights.count == 2)
    }

    @Test func onlyRowsWithLiveDataCreditAvinor() {
        let oslo = flight("free:SAS1461:ENGM:2026-12-23", "ENGM", "EKCH")
        #expect(SearchView.creditsAvinor(.live(oslo)))
        #expect(!SearchView.creditsAvinor(.live(flight("free:UAL990:KSFO:2026-12-23"))))
        #expect(MyFlightsView.creditsAvinor(.init(id: "a", departure: .now, kind: .followed(oslo))))
        #expect(!MyFlightsView.creditsAvinor(.init(id: "b", departure: .now, kind: .followed(flight("free:UAL990:KSFO:2026-12-23")))))
    }

    @Test func theWidgetLinkIsItsOwn() {
        #expect(FlightLink.isAvinor(FlightLink.avinorURL))
        #expect(FlightLink.flightID(from: FlightLink.avinorURL) == nil)
        #expect(FlightLink.searchQuery(from: FlightLink.avinorURL) == nil)
        #expect(!FlightLink.isPassport(FlightLink.avinorURL))
        #expect(!FlightLink.isAvinor(FlightLink.passportURL))
    }

    @Test func acknowledgementsLinkTheFreeSources() throws {
        func hosts(_ name: String) throws -> [String] {
            try #require(AcknowledgementsView.entries.first { $0.name == name }, "no entry for \(name)")
                .links.compactMap { $0.host() }
        }
        #expect(try hosts("Avinor") == ["www.avinor.no"])
        #expect(try hosts("adsb.lol") == ["www.adsb.lol", "opendatacommons.org"])
        #expect(try hosts("adsb.fi") == ["adsb.fi"])
        #expect(try hosts("Environment and Climate Change Canada") == ["eccc-msc.github.io"])
    }
}
