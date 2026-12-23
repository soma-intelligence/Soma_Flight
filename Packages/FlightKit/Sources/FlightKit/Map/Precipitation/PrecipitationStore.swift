import Foundation
import Observation

/// The globe's rain layer: off until its button is tapped, then the forecast for the current hour, renewed each hour
/// while the app is on screen.
@MainActor @Observable
public final class PrecipitationStore {
    /// The button is on.
    public private(set) var isOn = false
    public private(set) var map: PrecipitationMap?
    private let service: any PrecipitationService
    private let now: @Sendable () -> Date

    public init(service: any PrecipitationService, now: @escaping @Sendable () -> Date = { .now }) {
        self.service = service; self.now = now
    }

    /// What the globe draws: nothing while the layer is off.
    public var shown: PrecipitationMap? { isOn ? map : nil }
    /// On, with nothing to draw yet.
    public var isLoading: Bool { isOn && map == nil }

    public func toggle() {
        isOn.toggle()
        // A map from an earlier hour is not shown again as if it were current.
        if isOn, let map, map.validAt != GeoMetPrecipitationService.hour(of: now()) { self.map = nil }
    }

    /// Loads this hour's map unless it is there already. False when nothing can be shown: the layer goes off.
    func refresh() async -> Bool {
        let date = now()
        if map?.validAt == GeoMetPrecipitationService.hour(of: date) { return true }
        do {
            let grid = try await service.precipitation(at: date)
            let made = await Task.detached(priority: .userInitiated) { PrecipitationMap(grid) }.value
            guard !Task.isCancelled else { return true }
            map = made
            return true
        } catch {
            if Task.isCancelled || map != nil { return true }
            isOn = false
            return false
        }
    }

    /// Keeps the layer current until cancelled; `failed` runs when it could not be loaded.
    public func run(failed: () -> Void) async {
        while isOn, !Task.isCancelled {
            guard await refresh() else { return failed() }
            // At the next hour, or in five minutes when this hour's map did not come.
            let hour = GeoMetPrecipitationService.hour(of: now())
            let wait = map?.validAt == hour ? hour.addingTimeInterval(3601).timeIntervalSince(now()) : 300
            try? await Task.sleep(for: .seconds(max(1, wait)))
        }
    }
}
