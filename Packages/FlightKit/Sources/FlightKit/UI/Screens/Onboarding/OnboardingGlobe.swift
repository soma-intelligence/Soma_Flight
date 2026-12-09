import MapKit
import SwiftUI

/// The satellite globe behind the onboarding. On the entry it turns slowly; on the first live flight it
/// spins to AF 84's route, draws the arc from CDG up to the plane and puts the plane where it is now; on the
/// last step it stays on the route under My Flights. Reduce Motion: no spin, the camera jumps, the arc
/// shows at once.
struct OnboardingGlobe: View {
    enum Mode: Equatable { case hero, route, hidden }

    var mode: Mode
    var demo: OnboardingDemo?
    /// Share of the route flown, where the plane is.
    var progress: Double
    /// The route is on screen: the arc draws once, the plane appears at its end.
    var showRoute: Bool

    @State private var longitude = -40.0
    @State private var position: MapCameraPosition = .camera(OnboardingGlobe.camera(lat: 30, lon: -40, distance: 24_000_000))
    @State private var drawn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func camera(lat: Double, lon: Double, distance: Double) -> MapCamera {
        MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), distance: distance, heading: 0, pitch: 0)
    }

    var body: some View {
        Map(position: $position, interactionModes: []) {
            if showRoute, let demo, drawn > 0 {
                let path = demo.path
                let end = max(2, Int(Double(path.count - 1) * min(drawn, progress)) + 1)
                MapPolyline(coordinates: Array(path.prefix(end)))
                    .stroke(Color(red: 0.23, green: 0.51, blue: 0.96), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                MapPolyline(coordinates: Array(path.suffix(from: min(path.count - 1, end - 1))))
                    .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 5]))
                if drawn >= progress - 0.01 {
                    Annotation("", coordinate: demo.position(at: progress), anchor: .center) {
                        Image(systemName: "airplane")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(red: 0.96, green: 0.71, blue: 0.27))
                            .rotationEffect(.degrees(demo.heading(at: progress) - 90))
                            .shadow(color: .black.opacity(0.6), radius: 4)
                            .transition(.scale.combined(with: .opacity))
                    }
                    .annotationTitles(.hidden)
                }
                Annotation("", coordinate: demo.from, anchor: .center) { Circle().fill(.white).frame(width: 7, height: 7) }
                    .annotationTitles(.hidden)
                Annotation("", coordinate: demo.to, anchor: .center) { Circle().fill(.white).frame(width: 7, height: 7) }
                    .annotationTitles(.hidden)
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .mapControlVisibility(.hidden)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .opacity(mode == .hidden ? 0 : 1)
        .scaleEffect(mode == .hidden && !reduceMotion ? 0.85 : 1)
        .animation(.spring(duration: 0.9, bounce: 0.1), value: mode)
        // The slow turn of the entry.
        .task(id: mode == .hero && !reduceMotion) {
            guard mode == .hero, !reduceMotion else { return }
            var last = Date.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                let now = Date.now
                longitude = SpinningGlobe.advanced(longitude, by: now.timeIntervalSince(last) * 3)
                last = now
                position = .camera(Self.camera(lat: 30, lon: longitude, distance: 24_000_000))
            }
        }
        // The spin to the route, then the arc drawn up to the plane.
        .task(id: showRoute) {
            guard showRoute, let demo else { drawn = 0; return }
            let mid = demo.position(at: 0.5)
            let target = Self.camera(lat: mid.latitude + 8, lon: mid.longitude, distance: 19_000_000)
            if reduceMotion {
                position = .camera(target)
                drawn = 1
                return
            }
            withAnimation(.easeInOut(duration: 1.5)) { position = .camera(target) }
            try? await Task.sleep(for: .seconds(1.5))
            let steps = 40
            for i in 1...steps {
                if Task.isCancelled { return }
                let x = Double(i) / Double(steps)
                withAnimation(.linear(duration: 1.3 / Double(steps))) { drawn = (1 - pow(1 - x, 3)) * progress }
                try? await Task.sleep(for: .seconds(1.3 / Double(steps)))
            }
            withAnimation(OnboardingMotion.pop) { drawn = 1 }
        }
    }
}
