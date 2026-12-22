import SwiftUI

// The moving parts of the animated Live Activity and widget (FL-32): the arc with the plane, the ring,
// the countdown, the gate pill and the phase glyph. Rules for every one of them: 2 s or less, nothing
// moves on the Always-On display (`isLuminanceReduced`), Reduce Motion swaps springs for a fade and
// drops the plane's tween (it jumps to the new place).

// MARK: - Frozen clock

private struct ActivityFrozenClockKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// Draws countdowns as fixed text at the display's `now` instead of a ticking system timer, so a
    /// snapshot or a preview is the same on every run. The device never sets it.
    var activityFrozenClock: Bool {
        get { self[ActivityFrozenClockKey.self] }
        set { self[ActivityFrozenClockKey.self] = newValue }
    }
}

// MARK: - Animation rules

/// Durations of the FL-32 motion, all 2 s or less.
public enum ActivityMotion {
    /// The plane along the arc and the rings: one push, one move.
    public static let plane = Animation.spring(duration: 1.2, bounce: 0.15)
    /// Figures and words that change.
    public static let text = Animation.spring(duration: 0.5)
    /// The gate sliding in.
    public static let gate = Animation.spring(duration: 0.6, bounce: 0.2)
    /// What Reduce Motion uses instead of a spring.
    public static let fade = Animation.easeInOut(duration: 0.25)
    /// The gate change flash, whole.
    public static let flash: TimeInterval = 1.8
}

struct ActivityAnimationModifier<V: Equatable>: ViewModifier {
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var animation: Animation
    /// The Reduce Motion animation; nil jumps.
    var reduced: Animation?
    var value: V

    func body(content: Content) -> some View {
        content.animation(dimmed ? nil : (reduceMotion ? reduced : animation), value: value)
    }
}

extension View {
    /// `animation(_:value:)` under the FL-32 rules: none on Always-On, `reduced` with Reduce Motion.
    func activityAnimation<V: Equatable>(_ animation: Animation, reduced: Animation? = ActivityMotion.fade,
                                         value: V) -> some View {
        modifier(ActivityAnimationModifier(animation: animation, reduced: reduced, value: value))
    }

    /// Figures that roll (`numericText`), or fade with Reduce Motion.
    func activityNumeric<V: Equatable>(_ value: V, countsDown: Bool = true) -> some View {
        modifier(ActivityNumericModifier(value: value, countsDown: countsDown))
    }
}

struct ActivityNumericModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var value: V
    var countsDown: Bool

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: countsDown))
            .activityAnimation(ActivityMotion.text, value: value)
    }
}

// MARK: - Countdown

/// The countdown: a system timer that ticks on its own between pushes (`Text(timerInterval:)`), or the
/// same figures fixed at the display's `now` under `activityFrozenClock`. With no countdown running, the
/// time or word that replaces it, rolling when it changes.
public struct ActivityCountdown: View {
    @Environment(\.activityFrozenClock) private var frozen
    let display: FlightActivityDisplay

    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        let now = display.now ?? .now
        Group {
            if let target = display.countdownTarget, target > now, !frozen {
                Text(timerInterval: now...target, countsDown: true, showsHours: target.timeIntervalSince(now) >= 3600)
            } else {
                Text(ui: display.countdownText).activityNumeric(display.countdownText)
            }
        }
        .monospacedDigit()
    }
}

// MARK: - Phase glyph

/// The phase's symbol, replaced with the symbol effect when the phase changes.
public struct ActivityPhaseGlyph: View {
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let display: FlightActivityDisplay

    public init(_ display: FlightActivityDisplay) { self.display = display }

    /// Gate yellow when boarding, route blue at the gate, plane yellow in the air, green once down.
    var tint: Color {
        switch display.phase {
        case .scheduled: ActivityPalette.route
        case .boarding: ActivityPalette.gate
        case .taxiing, .airborne: ActivityPalette.plane
        case .landed: ActivityPalette.onTime
        case .canceled: ActivityPalette.secondary
        case .diverted: ActivityPalette.diverted
        }
    }

    public var body: some View {
        Image(systemName: display.phaseSymbol)
            .foregroundStyle(tint)
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .animation(dimmed ? nil : (reduceMotion ? ActivityMotion.fade : ActivityMotion.text), value: display.phaseSymbol)
            .accessibilityHidden(true)
    }
}

// MARK: - Plane

/// The plane of the mockup, nose along +x, 24 pt across at scale 1, centred on the origin.
struct PlaneGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        return Self.unit.applying(CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: s, y: s))
    }

    /// The outline in a 24 x 24 box around (0, 0).
    static let unit: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 12, y: 0))
        p.addCurve(to: CGPoint(x: 9, y: -1.5), control1: CGPoint(x: 12, y: -1.1), control2: CGPoint(x: 10.6, y: -1.5))
        for (x, y) in [(3.2, -1.5), (-3, -9.2), (-5.4, -9.2), (-1.9, -1.5), (-7, -1.5), (-9, -4.1), (-10.7, -4.1),
                       (-9.5, 0), (-10.7, 4.1), (-9, 4.1), (-7, 1.5), (-1.9, 1.5), (-5.4, 9.2), (-3, 9.2),
                       (3.2, 1.5), (9, 1.5)] {
            p.addLine(to: CGPoint(x: x, y: y))
        }
        p.addCurve(to: CGPoint(x: 12, y: 0), control1: CGPoint(x: 10.6, y: 1.5), control2: CGPoint(x: 12, y: 1.1))
        p.closeSubpath()
        return p
    }()
}

// MARK: - Arc

/// A route arc as fractions of its frame: from `a` to `b`, bent towards `c` (a quadratic curve).
public struct ArcGeometry: Sendable, Hashable {
    public var a: CGPoint, b: CGPoint, c: CGPoint

    public init(a: CGPoint, b: CGPoint, c: CGPoint) { self.a = a; self.b = b; self.c = c }

    func points(in r: CGRect) -> (CGPoint, CGPoint, CGPoint) {
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: r.minX + p.x * r.width, y: r.minY + p.y * r.height) }
        return (at(a), at(b), at(c))
    }

    func path(in r: CGRect) -> Path {
        let (a, b, c) = points(in: r)
        var p = Path(); p.move(to: a); p.addQuadCurve(to: b, control: c)
        return p
    }

    /// The point at `t` of the curve and the heading there.
    func point(_ t: CGFloat, in r: CGRect) -> (CGPoint, Angle) {
        let (a, b, c) = points(in: r)
        func q(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        }
        let t = min(max(t, 0.0005), 0.9995)
        let back = q(max(0, t - 0.005)), ahead = q(min(1, t + 0.005))
        return (q(t), .radians(atan2(ahead.y - back.y, ahead.x - back.x)))
    }

    /// The island's arc: 336 x 50 in the mockup, ends low, top just under the frame. (Decimal literals:
    /// `CGPoint(x: 8 / 336, ...)` would pick the Int initializer and divide to 0.)
    public static let island = ArcGeometry(a: CGPoint(x: 8.0 / 336, y: 42.0 / 50), b: CGPoint(x: 328.0 / 336, y: 42.0 / 50),
                                           c: CGPoint(x: 0.5, y: -8.0 / 50))
    /// The lock screen card's arc on the night map: 380 x 160 in the mockup.
    public static let nightMap = ArcGeometry(a: CGPoint(x: 34.0 / 380, y: 112.0 / 160), b: CGPoint(x: 346.0 / 380, y: 108.0 / 160),
                                             c: CGPoint(x: 190.0 / 380, y: 44.0 / 160))
}

/// The arc between `from` and `to` (0...1 along it), animatable: the flown part grows with a spring.
struct ArcSegment: Shape {
    var geometry: ArcGeometry
    var from: Double
    var to: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(from, to) }
        set { from = newValue.first; to = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let lo = min(max(from, 0), 1), hi = min(max(to, 0), 1)
        guard hi > lo else { return Path() }
        return geometry.path(in: rect).trimmedPath(from: lo, to: hi)
    }
}

/// The plane placed on the arc at `progress`, turned along it. Animatable, so a new progress moves it
/// along the curve rather than across.
struct ArcPlane: Shape {
    var geometry: ArcGeometry
    var progress: Double
    var size: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let (p, angle) = geometry.point(CGFloat(progress), in: rect)
        let s = size / 24
        return PlaneGlyph.unit.applying(CGAffineTransform(scaleX: s, y: s)
            .concatenating(CGAffineTransform(rotationAngle: angle.radians))
            .concatenating(CGAffineTransform(translationX: p.x, y: p.y)))
    }
}

/// The route: the rest dashed, the flown part solid in the route colour, a dot at the origin, a ring at
/// the destination and the plane where the flight is. The plane moves with a 1.2 s spring at each push.
public struct ActivityRouteArc: View {
    let display: FlightActivityDisplay
    var geometry: ArcGeometry
    var flown: CGFloat
    var rest: CGFloat
    var plane: CGFloat

    public init(_ display: FlightActivityDisplay, geometry: ArcGeometry = .island, flown: CGFloat = 3.2,
                rest: CGFloat = 2, plane: CGFloat = 20) {
        self.display = display; self.geometry = geometry; self.flown = flown; self.rest = rest; self.plane = plane
    }

    public var body: some View {
        let p = display.progress
        let color = display.routeColor
        let dimmed = display.state.status == .canceled
        ZStack {
            ArcSegment(geometry: geometry, from: p, to: 1)
                .stroke(color.opacity(0.5), style: StrokeStyle(lineWidth: rest, lineCap: .round, dash: [3, 5]))
            ArcSegment(geometry: geometry, from: 0, to: p)
                .stroke(color.opacity(dimmed ? 0.4 : 1), style: StrokeStyle(lineWidth: flown, lineCap: .round))
            ArcEnd(geometry: geometry, origin: true).fill(.white)
            ArcEnd(geometry: geometry, origin: false).stroke(.white, lineWidth: 1.8)
            ArcPlane(geometry: geometry, progress: p, size: plane)
                .fill(dimmed ? ActivityPalette.secondary : ActivityPalette.plane)
        }
        .activityAnimation(ActivityMotion.plane, reduced: nil, value: p)
        .accessibilityHidden(true)
    }
}

/// The dot at the origin (filled) or the ring at the destination (stroked).
struct ArcEnd: Shape {
    var geometry: ArcGeometry
    var origin: Bool

    func path(in rect: CGRect) -> Path {
        let (a, b, _) = geometry.points(in: rect)
        let p = origin ? a : b
        let r: CGFloat = origin ? 3.6 : 3.4
        return Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }
}

// MARK: - Gate pill

/// The gate change flash: a yellow pulse and a small swell, 1.8 s in all.
struct GateFlash {
    var scale: CGFloat = 1
    var glow: Double = 0
}

/// The flight sheet's yellow gate badge. A new gate pushes the old one out upwards and slides in from
/// below; on a gate change (`changedFrom`) it swells and pulses yellow twice, 1.8 s, and keeps a thin
/// yellow halo for that update.
public struct ActivityGatePill: View {
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let gate: String
    var changedFrom: String?
    var size: CGFloat

    public init(_ gate: String, changedFrom: String? = nil, size: CGFloat = 15) {
        self.gate = gate; self.changedFrom = changedFrom; self.size = size
    }

    public var body: some View {
        let radius = size * 0.53
        let pill = ZStack {
            Text(ui: gate)
                .id(gate)
                .transition(reduceMotion ? .opacity : .push(from: .bottom))
        }
        .font(.system(size: size, weight: .bold).monospacedDigit())
        .foregroundStyle(.black)
        .lineLimit(1)
        .padding(.horizontal, size * 0.6)
        .padding(.vertical, size * 0.27)
        .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(ActivityPalette.gate))
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .activityAnimation(ActivityMotion.gate, value: gate)
        .background {
            if changedFrom != nil {
                RoundedRectangle(cornerRadius: radius + 2.5, style: .continuous)
                    .stroke(ActivityPalette.gate.opacity(0.55), lineWidth: 1.5)
                    .padding(-2.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(changedFrom.map { String(localized: "Gate changed from \($0) to \(gate)", bundle: .main) } ?? "Gate \(gate)")

        if dimmed || reduceMotion {
            pill
        } else {
            pill.keyframeAnimator(initialValue: GateFlash(), trigger: changedFrom.map { "\($0)>\(gate)" }) { content, v in
                content
                    .scaleEffect(v.scale)
                    .shadow(color: ActivityPalette.gate.opacity(v.glow), radius: 7 * v.glow)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    CubicKeyframe(1.1, duration: 0.45)
                    SpringKeyframe(1, duration: 0.3)
                    LinearKeyframe(1, duration: 1.05)
                }
                KeyframeTrack(\.glow) {
                    LinearKeyframe(0.7, duration: 0.05)
                    LinearKeyframe(0, duration: 0.4)
                    LinearKeyframe(0.6, duration: 0.45)
                    LinearKeyframe(0, duration: 0.45)
                    LinearKeyframe(0, duration: 0.45)
                }
            }
        }
    }
}
