#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Faults are scoped to one fake environment. Nothing is stored in defaults or sent to a server.
public enum FlightQualityScenario: String, CaseIterable, Sendable {
    case normal, offline, coldOffline, slow, coldSlow, server, rateLimit, partial, stale
    /// Reads work; every save is refused.
    case saveFails
    /// A flight of one year ago today, and journal photos on five flights.
    case memories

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
        if scenario == .memories { try await addMemories() }
        fixedConnectivity = !scenario.offline
        await setLabScenario(scenario)
    }

    private func addMemories() async throws {
        let date = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .now
        let recent = try await history.pastFlights().prefix(4)
        let trip = try await history.add(PastFlight(date: date, ident: "AF84", originIcao: "LFPG", destinationIcao: "KSFO",
                                                    airline: "AFR", aircraftType: "B77W", distanceKm: 8_950,
                                                    blockMinutes: 660, source: .manual))
        let shelf = journal.journal(for: nil)
        for (i, flight) in ([trip] + recent).enumerated() { _ = try await shelf.add(LabPhoto.sky(i), to: flight.id) }
    }

    func setLabScenario(_ scenario: FlightQualityScenario) async {
        guard let service = flights as? FakeFlightService else { return }
        await service.setLabScenario(scenario)
        await (history as? FakeHistoryService)?.setLabScenario(scenario)
        await (friends as? FakeFriendsService)?.setLabScenario(scenario)
        await (airports as? FakeAirportService)?.setLabScenario(scenario)
    }
}

/// Drawn stand-ins for a traveller's photos: a sky, a sun and a horizon, a different hour each.
enum LabPhoto {
    static func sky(_ i: Int) -> Data {
        let hours: [(top: [CGFloat], bottom: [CGFloat])] = [
            ([0.16, 0.24, 0.52], [0.98, 0.62, 0.42]), ([0.20, 0.52, 0.86], [0.78, 0.90, 0.98]),
            ([0.10, 0.10, 0.28], [0.52, 0.30, 0.56]), ([0.36, 0.60, 0.80], [0.98, 0.88, 0.70]),
            ([0.06, 0.16, 0.24], [0.30, 0.62, 0.66]),
        ]
        let sky = hours[i % hours.count], side = 900
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorSpace: space, colorComponents: sky.bottom + [1] + sky.top + [1],
                                        locations: [0.25, 1], count: 2) else { return Data() }
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: side), options: [.drawsBeforeStartLocation])
        ctx.setFillColor(CGColor(red: 1, green: 0.95, blue: 0.82, alpha: 0.95))
        ctx.fillEllipse(in: CGRect(x: 180 + i * 110, y: 380 + (i % 3) * 90, width: 120, height: 120))
        ctx.setFillColor(CGColor(red: sky.top[0] * 0.5, green: sky.top[1] * 0.5, blue: sky.top[2] * 0.5, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: -300 + i * 60, y: -520, width: 1_500, height: 760))
        let out = NSMutableData()
        guard let image = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : Data()
    }
}
#endif
