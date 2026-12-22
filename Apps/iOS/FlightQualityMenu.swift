#if DEBUG
import FlightKit
import SwiftUI

/// Opt in with -useFakes YES -qualityLab normal. Only the in-memory demo services are changed.
struct FlightQualityMenu: View {
    let home: HomeModel
    @State private var mode = FlightQualityScenario(rawValue: UserDefaults.standard.string(forKey: "qualityLab") ?? "") ?? .normal
    @State private var changing = false

    var body: some View {
        Menu {
            Section {
                forMode(.normal, "Online")
                forMode(.offline, "Offline")
                forMode(.slow, "Slow response · 15s")
                forMode(.server, "Server unavailable")
                forMode(.rateLimit, "Rate limit")
                forMode(.partial, "Missing flight updates")
                forMode(.saveFails, "Saving fails")
            } header: {
                Text(verbatim: "Flight Quality Lab · \(mode.rawValue)")
            }
            Section {
                event("gate", "Change gate to G42")
                event("cancel", "Cancel flight")
            } header: {
                Text(verbatim: "UA 1527")
            }
            .disabled(mode != .normal || nextFlight == nil)
        } label: {
            Image(systemName: "testtube.2")
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: "Flight Quality Lab"))
        .accessibilityIdentifier("qualityLab.menu")
        .disabled(changing)
    }

    private var nextFlight: Flight? { home.myFlights.upcoming.first { $0.ident == "UA1527" } }

    private func forMode(_ scenario: FlightQualityScenario, _ title: String) -> some View {
        Button {
            changing = true
            Task {
                let reconnect = !home.connectivity.isOnline && !scenario.offline
                await home.env.setLabScenario(scenario)
                mode = scenario
                home.connectivity.set(online: !scenario.offline)
                // Let the same observer used by a real network recovery do the work.
                if !reconnect {
                    async let flights: Void = home.myFlights.load()
                    async let passport: Void = home.passport.load()
                    async let friends: Void = home.friends.load()
                    _ = await (flights, passport, friends)
                }
                changing = false
            }
        } label: {
            Text(verbatim: title)
        }
        .accessibilityIdentifier("qualityLab.\(scenario.rawValue)")
    }

    private func event(_ id: String, _ title: String) -> some View {
        Button {
            guard var flight = nextFlight, let fake = home.env.flights as? FakeFlightService else { return }
            if id == "gate" { flight.gateOrigin = "G42" }
            else { flight.status = .canceled }
            flight.updatedAt = .now
            Task { await fake.push(flight) }
        } label: {
            Text(verbatim: title)
        }
        .accessibilityIdentifier("qualityLab.\(id)")
    }
}
#endif
