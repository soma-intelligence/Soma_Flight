import Synchronization
import SwiftUI

/// Gear-up floors computed so far, by `AircraftGeometry.cacheKey`.
private let floorCache = Mutex<[String: Double]>([:])

/// The proportions of a type, in flight with the gear up: they size the photoreal pictures (`AircraftImage`,
/// `AircraftTail`). The geometry is never drawn on a screen: the owner refused our drawn aircraft (2026-12-23).
extension AircraftGeometry {
    /// `floorM(gearDown:)` of a type's drawing, worked out once per type.
    static func floor(type: AircraftType?, gearDown: Bool) -> Double {
        guard !gearDown else { return 0 }
        let key = cacheKey(type)
        if let held = floorCache.withLock({ $0[key] }) { return held }
        let value = geometry(type: type).floorM(gearDown: false)
        floorCache.withLock { $0[key] = value }
        return value
    }

    /// The lowest point drawn, in metres: the ground with the gear down, else the lowest part that is not
    /// gear (an engine or the belly fairing), less a hair of margin.
    func floorM(gearDown: Bool) -> Double {
        guard !gearDown else { return 0 }
        let lowest = shapes.lazy.filter { $0.layer != .gear && $0.layer != .gearFar }
            .map { $0.path.boundingRect.minY }.min() ?? 0
        return max(0, lowest - 0.08)
    }

    /// Width over height of a type's profile: the space its picture takes until it is decoded.
    static func aspect(type: AircraftType?) -> CGFloat {
        let g = geometry(type: type)
        return g.lengthM / (g.heightM - floor(type: type, gearDown: false))
    }
}
