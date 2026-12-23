import MapKit
import SwiftUI

/// The satellite globe behind the onboarding. On the entry it comes closer while AF 84 flies its arc from CDG
/// to where it is now, then drifts slowly; on the first live flight it turns to the route and flies the arc
/// again; on the last step it stays on the route under My Flights. Reduce Motion: no drift, the camera jumps,
/// the arc shows at once.
struct OnboardingGlobe: View {
    enum Mode: Equatable { case hero, route, hidden }

    var mode: Mode
    var demo: OnboardingDemo?
    /// Share of the route flown, where the plane is.
    var progress: Double
    /// The route is on screen: the plane flies up to its place, drawing the arc behind it.
    var showRoute: Bool
    /// The plane has reached its place.
    var onArrival: () -> Void = {}

    /// Seconds from the start of the movement to the plane in its place.
    static let arrival = 1.6
    private static let approach = 1.6
    private static let lead = 0.4
    private static let hero = camera(lat: 38, lon: -48, distance: 24_000_000)
    /// Farther out: the approach starts on a small globe, whose few map tiles are quick to load.
    private static let far = camera(lat: 24, lon: -78, distance: 38_000_000)

    @State private var position: MapCameraPosition = .camera(OnboardingGlobe.far)
    @State private var drawn = 0.0
    /// The entry has played: coming back to it finds the globe in place.
    @State private var arrived = false
    /// Seconds swayed so far, kept while the app is away so the globe goes on from where it was.
    @State private var swayed = 0.0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func camera(lat: Double, lon: Double, distance: Double) -> MapCamera {
        MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), distance: distance, heading: 0, pitch: 0)
    }

    var body: some View {
        Map(position: $position, interactionModes: []) {
            if showRoute, let demo {
                MapPolyline(coordinates: demo.path)
                    .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 5]))
                ForEach(Array(demo.flown(at: drawn, parked: drawn >= progress).enumerated()), id: \.offset) { _, piece in
                    MapPolyline(coordinates: piece)
                        .stroke(Color(red: 0.23, green: 0.51, blue: 0.96), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
                Annotation("", coordinate: demo.from, anchor: .center) { Circle().fill(.white).frame(width: 7, height: 7) }
                    .annotationTitles(.hidden)
                Annotation("", coordinate: demo.to, anchor: .center) { Circle().fill(.white).frame(width: 7, height: 7) }
                    .annotationTitles(.hidden)
                if drawn > 0 {
                    Annotation("", coordinate: demo.position(at: drawn), anchor: .center) {
                        Image(systemName: "airplane")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(red: 0.96, green: 0.71, blue: 0.27))
                            .rotationEffect(.degrees(demo.heading(at: drawn) - 90))
                            .shadow(color: .black.opacity(0.6), radius: 4)
                            .accessibilityHidden(true)
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .mapControlVisibility(.hidden)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .opacity(mode == .hidden ? 0 : 1)
        .scaleEffect(mode == .hidden && !reduceMotion ? 0.92 : 1)
        .animation(OnboardingMotion.spring(reduceMotion), value: mode)
        // Only while the app is on screen: a launch runs the first screen before the system shows it.
        .task(id: CameraKey(mode: mode, active: active)) { if active { await moveCamera() } }
        .task(id: FlightKey(mode: mode, ready: showRoute && demo != nil, active: active)) { if active { await fly() } }
    }

    private var active: Bool { scenePhase == .active }

    private struct CameraKey: Equatable { var mode: Mode; var active: Bool }
    private struct FlightKey: Equatable { var mode: Mode; var ready: Bool; var active: Bool }

    private func moveCamera() async {
        switch mode {
        case .hidden: return
        case .hero:
            guard !reduceMotion, !arrived else { return await drift() }
            await FramePace.settled()
            // Left meanwhile: the next page has the camera now.
            guard !Task.isCancelled else { return }
            withAnimation(.timingCurve(0.4, 0, 0.1, 1, duration: Self.approach)) { position = .camera(Self.hero) }
            try? await Task.sleep(for: .seconds(Self.approach))
            guard !Task.isCancelled else { return }
            arrived = true
            await drift()
        case .route:
            guard let mid = demo?.position(at: 0.5) else { return }
            let target = MapCameraPosition.camera(Self.camera(lat: mid.latitude + 14, lon: mid.longitude, distance: 25_000_000))
            withAnimation(reduceMotion ? nil : .smooth(duration: Self.approach)) { position = target }
        }
    }

    /// The entry's slow sway, in steps too small to see. It stays around the Atlantic: a full turn would carry
    /// the route out of sight.
    private func drift() async {
        guard !reduceMotion else { position = .camera(Self.hero); return }
        let centre = Self.hero.centerCoordinate
        var last = Date.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
            let now = Date.now
            swayed += now.timeIntervalSince(last)
            last = now
            let longitude = centre.longitude + Self.sway(at: swayed)
            position = .camera(Self.camera(lat: centre.latitude, lon: longitude, distance: Self.hero.distance))
        }
    }

    /// Degrees east of the hero camera after `seconds`: 12 at most, one sway in two minutes.
    nonisolated static func sway(at seconds: Double) -> Double { 12 * sin(seconds / 120 * 2 * .pi) }

    /// The plane flies from CDG to its place, slowing as it gets there.
    private func fly() async {
        guard showRoute, demo != nil else { drawn = 0; return }
        guard !reduceMotion, mode != .hero || !arrived else { drawn = progress; return onArrival() }
        // Back from the background: the plane is there already.
        if drawn >= progress - 0.01 { return onArrival() }
        if mode == .hero { await FramePace.settled() }
        try? await Task.sleep(for: .seconds(Self.lead))
        guard !Task.isCancelled else { return }
        let start = Date.now, duration = Self.arrival - Self.lead
        while !Task.isCancelled {
            let x = min(1, Date.now.timeIntervalSince(start) / duration)
            drawn = progress * (1 - pow(1 - x, 3))
            if x >= 1 { return onArrival() }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }
}

/// Waits for the screen to draw smoothly. Making a satellite map holds the main thread for a moment, and an
/// animation started under it would be over before its first frame.
public enum FramePace {
    @MainActor public static func settled(within limit: Duration = .seconds(2)) async {
        let clock = ContinuousClock(), end = clock.now + limit
        var smooth = 0, last = clock.now
        while smooth < 4, clock.now < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            let now = clock.now
            smooth = now - last < .milliseconds(40) ? smooth + 1 : 0
            last = now
        }
    }
}
