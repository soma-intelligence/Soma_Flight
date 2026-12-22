#if DEBUG
import Foundation

/// Faults are scoped to one fake environment. Nothing is stored in defaults or sent to a server.
public enum FlightQualityScenario: String, CaseIterable, Sendable {
    case normal, offline, coldOffline, slow, coldSlow, server, rateLimit, partial, stale
    /// Reads work; every save is refused.
    case saveFails

    public var offline: Bool { self == .offline || self == .coldOffline }

    var error: APIError? {
        switch self {
        case .offline, .coldOffline: .offline
        case .server: .providerUnavailable
        case .rateLimit: .rateLimited
        default: nil
        }
    }

    /// What a save meets: the scenario's own failure, or the refusal of `saveFails`.
    var writeError: APIError? { self == .saveFails ? .providerUnavailable : error }

    /// Holds a read for as long as the slow scenarios take to answer.
    func wait() async throws(APIError) {
        guard self == .slow || self == .coldSlow else { return }
        do { try await Task.sleep(for: .seconds(15)) } catch { throw .providerUnavailable }
    }
}

public extension AppEnvironment {
    /// Cold start has no saved copy. The same service has real seed rows to return on reconnection.
    mutating func prepareLab(_ scenario: FlightQualityScenario) async throws {
        guard let service = flights as? FakeFlightService else { return }
        if [.offline, .server, .rateLimit, .slow].contains(scenario) {
            let rows = try await service.followed()
            await cache.save(flights: rows)
            await cache.save(past: try await history.pastFlights())
            // The Friends tab as it was left, and the flight in the air opened once with its booking filled in.
            await makeFriendsStore(owner: nil).load()
            if let flight = rows.first(where: { $0.position != nil }) {
                try await service.saveFollowDetails(flight.id, FollowDetails(seat: "12A", bookingCode: "QX7M2P",
                                                                             notes: "Lounge on the upper level"))
                await makeFlightDetailStore(id: flight.id, owner: nil).load()
            }
        }
        fixedConnectivity = !scenario.offline
        await setLabScenario(scenario)
    }

    func setLabScenario(_ scenario: FlightQualityScenario) async {
        guard let service = flights as? FakeFlightService else { return }
        await service.setLabScenario(scenario)
        await (history as? FakeHistoryService)?.setLabScenario(scenario)
        await (friends as? FakeFriendsService)?.setLabScenario(scenario)
        await (airports as? FakeAirportService)?.setLabScenario(scenario)
    }
}
#endif
