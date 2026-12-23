import SwiftUI

// Widget A "Ring" (FL-32, approved mockup), the small home screen Next Flight: the countdown in a ring
// with the plane on it and the gate under it. The ring moves one timeline entry per 15 minutes
// (`WidgetTimeline.ringStep`); the countdown is a system timer that ticks on its own.

public extension FlightWidgetDisplay {
    /// The Live Activity's display of the flight with the clock at the entry's date, for the phase and
    /// the countdown.
    var ringActivity: FlightActivityDisplay {
        var d = activity
        d.now = date
        return d
    }

    /// How full the ring is at the entry: the last three hours to departure fill it before take-off, then
    /// the flight in steps of `WidgetTimeline.ringStep` from the departure, full once down.
    var ringFraction: Double {
        let d = ringActivity
        switch d.phase {
        case .scheduled, .boarding: return d.ringFraction
        case .landed: return 1
        case .taxiing, .canceled, .diverted: return 0
        case .airborne:
            guard let out = flight.bestOut, let inn = flight.bestIn, inn > out else { return d.progress }
            let step = WidgetTimeline.ringStep
            let elapsed = (date.timeIntervalSince(out) / step).rounded(.down) * step
            return min(1, max(0, elapsed / inn.timeIntervalSince(out)))
        }
    }
}

public struct NextFlightRingView: View {
    let display: FlightWidgetDisplay
    public init(_ display: FlightWidgetDisplay) { self.display = display }

    var ringColor: Color {
        let d = display.ringActivity
        switch d.phase {
        case .scheduled, .boarding: return ActivityPalette.gate
        case .landed: return ActivityPalette.onTime
        default: return d.routeColor
        }
    }

    public var body: some View {
        VStack(spacing: 5) {
            ring
            if display.creditsAvinor { WidgetAvinorCredit(linked: false) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenSummaryWithCredit)
    }

    private var ring: some View {
        let d = display.ringActivity
        let fraction = display.ringFraction
        return GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line: CGFloat = 7
            let radius = (side - line) / 2
            ZStack {
                Circle().stroke(ActivityPalette.pill, lineWidth: line)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                RingPlane(fraction: fraction, radius: radius)
                    .fill(ActivityPalette.plane)
                // Tighter in the smaller ring the credit leaves, so the plane clears the number.
                VStack(spacing: display.creditsAvinor ? 1 : 3) {
                    Text(ui: display.ident)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ActivityPalette.secondary)
                    Group {
                        if d.countdownRuns {
                            ActivityCountdown(d)
                        } else {
                            Text(ui: d.nightMapTitle).activityNumeric(d.nightMapTitle)
                        }
                    }
                    .font(.system(size: 27, weight: .bold).monospacedDigit())
                    .foregroundStyle(d.countdownColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: radius * 1.6)
                    if let gate = d.currentGate {
                        ActivityGatePill(gate, changedFrom: nil, size: 13)
                            .padding(.top, display.creditsAvinor ? 1 : 4)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
            .frame(width: side, height: side)
            .activityAnimation(ActivityMotion.plane, reduced: nil, value: fraction)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The plane on the ring at `fraction` from the top, clockwise, nose along the ring. Animatable, so a
/// new entry moves it round the ring.
struct RingPlane: Shape {
    var fraction: Double
    var radius: CGFloat
    var size: CGFloat = 18

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let angle = fraction * 2 * .pi - .pi / 2
        let p = CGPoint(x: rect.midX + radius * cos(angle), y: rect.midY + radius * sin(angle))
        let s = size / 24
        return PlaneGlyph.unit.applying(CGAffineTransform(scaleX: s, y: s)
            .concatenating(CGAffineTransform(rotationAngle: angle + .pi / 2))
            .concatenating(CGAffineTransform(translationX: p.x, y: p.y)))
    }
}

#Preview("Widget A, ring") {
    let flight = WidgetFlight(id: UUID(), ident: "AF84", airlineIcao: "AFR",
                              origin: WidgetAirport(code: "CDG", city: "Paris", timeZone: "Europe/Paris"),
                              destination: WidgetAirport(code: "SFO", city: "San Francisco", timeZone: "America/Los_Angeles"),
                              scheduledOut: ActivityPreview.out, scheduledIn: ActivityPreview.inn,
                              bestOut: ActivityPreview.out, bestIn: ActivityPreview.inn,
                              status: .scheduled, gateOrigin: "K40", gateDestination: "G91")
    var air = flight
    air.status = .enRoute
    return HStack(spacing: 16) {
        NextFlightRingView(FlightWidgetDisplay(flight, at: ActivityPreview.at(-100)))
        NextFlightRingView(FlightWidgetDisplay(air, at: ActivityPreview.at(250)))
    }
    .padding(16)
    .frame(width: 380, height: 170)
    .background(ActivityPalette.background)
    .environment(\.activityFrozenClock, true)
}
