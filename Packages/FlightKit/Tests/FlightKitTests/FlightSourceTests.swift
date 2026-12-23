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
        #expect(AvinorCredit.text == "Flight data from Avinor")
        #expect(AvinorCredit.url.host() == "www.avinor.no")
    }

    @Test func acknowledgementsLinkTheFreeSources() throws {
        func hosts(_ name: String) throws -> [String] {
            try #require(AcknowledgementsView.entries.first { $0.name == name }, "no entry for \(name)")
                .links.compactMap { $0.host() }
        }
        #expect(try hosts("Avinor") == ["www.avinor.no"])
        #expect(try hosts("adsb.lol") == ["www.adsb.lol", "opendatacommons.org"])
        #expect(try hosts("adsb.fi") == ["adsb.fi"])
    }
}
