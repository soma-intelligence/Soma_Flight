import SwiftUI

// Dynamic Island A "Arc" (FL-32, approved mockup motion-onboarding/flight): compact = phase glyph and
// gate (yellow) or arrival code, countdown on the right; minimal = progress ring round the plane;
// expanded = the two times either side of the camera, the route arc with the plane, the big countdown
// and the gate pill.

extension FlightActivityDisplay {
    /// The countdown's colour: white on time, else the delay colour.
    var countdownColor: Color { level == .onTime || level == .canceled ? ActivityPalette.primary : levelColor }
}

// MARK: - Compact

public struct FlightActivityArcCompactLeading: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        HStack(spacing: 5) {
            ActivityPhaseGlyph(display)
            Text(ui: display.compactLabel)
                .foregroundStyle(display.compactLabelIsGate ? ActivityPalette.gate : ActivityPalette.primary)
                .id(display.compactLabel)
                .transition(.push(from: .bottom))
                .activityAnimation(ActivityMotion.gate, value: display.compactLabel)
        }
        .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenSummary)
    }
}

public struct FlightActivityArcCompactTrailing: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        Group {
            // Once down the mockup's compact says "Landed"; the arrival gate is on the leading side.
            if display.phase == .landed {
                Text(ui: display.countdownLabel)
            } else {
                ActivityCountdown(display)
            }
        }
        .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
        .foregroundStyle(display.countdownColor)
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        // A system timer takes all the width it is offered: keep it to the compact side.
        .frame(maxWidth: 62, alignment: .trailing)
    }
}

// MARK: - Minimal

/// The ring fills over the last three hours to departure in gate yellow, then with the flight in the
/// route colour, round the yellow plane.
public struct FlightActivityArcMinimal: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    var ringColor: Color {
        switch display.phase {
        case .scheduled, .boarding: ActivityPalette.gate
        case .landed: ActivityPalette.onTime
        default: display.routeColor
        }
    }

    public var body: some View {
        let fraction = display.ringFraction
        ZStack {
            Circle().stroke(ActivityPalette.track, lineWidth: 2.6)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .activityAnimation(ActivityMotion.plane, reduced: nil, value: fraction)
            PlaneGlyph()
                .fill(ActivityPalette.plane)
                .frame(width: 12, height: 12)
                .rotationEffect(.degrees(-45))
        }
        .frame(width: 22, height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenSummary)
    }
}

// MARK: - Expanded

/// An end of the trip either side of the camera: "CDG 13:10" on the left, "15:20 SFO" on the right.
public struct FlightActivityArcEnd: View {
    let display: FlightActivityDisplay
    var departure: Bool

    public init(_ display: FlightActivityDisplay, departure: Bool) { self.display = display; self.departure = departure }

    public var body: some View {
        let code = departure ? display.attributes.originIata : display.attributes.destinationIata
        let time = departure ? display.departureTime : display.arrivalTime
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if departure {
                Text(verbatim: code).font(.system(size: 17, weight: .bold))
                Text(ui: time).font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(ActivityPalette.secondary)
                    .activityNumeric(time)
            } else {
                Text(ui: time).font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(ActivityPalette.secondary)
                    .activityNumeric(time)
                Text(verbatim: code).font(.system(size: 17, weight: .bold))
            }
        }
        .foregroundStyle(ActivityPalette.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenEnd(departure: departure))
    }
}

/// Under the camera: the arc with the plane, then the label and the big countdown on the left and the
/// gate on the right.
public struct FlightActivityArcBottom: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        VStack(spacing: 6) {
            ActivityRouteArc(display, geometry: .island, flown: 3.2, rest: 2, plane: 20)
                .frame(height: 50)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    // Canceled and diverted say it once, in big.
                    if display.phase != .canceled && display.phase != .diverted {
                        Text(ui: display.countdownLabel)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ActivityPalette.secondary)
                            .contentTransition(.opacity)
                            .activityAnimation(ActivityMotion.text, value: display.countdownLabel)
                    }
                    ActivityCountdown(display)
                        .font(.system(size: 28, weight: .bold).monospacedDigit())
                        .foregroundStyle(display.countdownColor)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Spacer(minLength: 8)
                if let gate = display.currentGate {
                    ActivityGatePill(gate, changedFrom: display.changedGate, size: 15)
                }
            }
            if let note = display.staleNote {
                Text(ui: note)
                    .font(.system(size: 12))
                    .foregroundStyle(ActivityPalette.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The whole expanded island in one view, for previews and snapshots: the two ends on the camera row,
/// the bottom under it. The extension places the same parts in the island's regions.
public struct FlightActivityArcExpanded: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                FlightActivityArcEnd(display, departure: true)
                Spacer(minLength: 120) // the camera
                FlightActivityArcEnd(display, departure: false)
            }
            .frame(height: 37)
            .padding(.top, 9)
            FlightActivityArcBottom(display)
                .padding(.top, -4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
    }
}

// MARK: - Previews

enum ActivityPreview {
    /// AF 84 of the mockup: leaves CDG 13:10 Paris (12:10 UTC, 2026-12-08), lands SFO 15:20 local.
    static let out = Date(timeIntervalSince1970: 1_796_731_800)
    static let inn = out.addingTimeInterval(670 * 60)
    static func at(_ minutes: Double) -> Date { out.addingTimeInterval(minutes * 60) }

    static let attributes = FlightActivityAttributes(
        flightId: UUID(), ident: "AF84", originIata: "CDG", destinationIata: "SFO",
        scheduledOut: out, scheduledIn: inn,
        originTimeZone: "Europe/Paris", destinationTimeZone: "America/Los_Angeles")

    /// The mockup's events, each drawn at its own moment (minutes from departure): at the gate, gate
    /// change, late, boarding, in the air, landed.
    static let phases: [(String, FlightActivityDisplay)] = {
        typealias S = FlightActivityAttributes.ContentState
        func d(_ s: S, _ now: Double) -> FlightActivityDisplay { FlightActivityDisplay(attributes, s, now: at(now)) }
        return [
            ("gate", d(S(status: .scheduled, gateOrigin: "K40", estimatedOut: out, estimatedIn: inn,
                         boardingAt: at(-40)), -160)),
            ("gateChange", d(S(status: .scheduled, gateOrigin: "K36", estimatedOut: out, estimatedIn: inn,
                               boardingAt: at(-40), gateChangedFrom: "K40"), -158)),
            ("late", d(S(status: .scheduled, gateOrigin: "K36", estimatedOut: at(25), estimatedIn: at(685),
                         boardingAt: at(-15)), -120)),
            ("boarding", d(S(status: .scheduled, gateOrigin: "K36", estimatedOut: at(25), estimatedIn: at(685),
                             boardingAt: at(-15)), -10)),
            ("air", d(S(status: .enRoute, gateOrigin: "K36", gateDestination: "G91", estimatedOut: at(25),
                        estimatedIn: at(685), progress: 0.37, phaseStartedAt: at(37)), 270)),
            ("landed", d(S(status: .landed, gateOrigin: "K36", gateDestination: "G91", estimatedOut: at(25),
                           estimatedIn: at(681), progress: 1, belt: "12", phaseStartedAt: at(676)), 686)),
        ]
    }()

    static func display(_ name: String) -> FlightActivityDisplay { phases.first { $0.0 == name }!.1 }
}

#Preview("Island A, compact") {
    VStack(spacing: 12) {
        ForEach(ActivityPreview.phases, id: \.0) { _, d in
            HStack {
                FlightActivityArcCompactLeading(d)
                Spacer()
                FlightActivityArcCompactTrailing(d)
            }
            .padding(.horizontal, 13)
            .frame(width: 232, height: 37)
            .background(.black, in: Capsule())
        }
    }
    .padding()
    .environment(\.activityFrozenClock, true)
}

#Preview("Island A, minimal") {
    HStack(spacing: 12) {
        ForEach(ActivityPreview.phases, id: \.0) { _, d in
            FlightActivityArcMinimal(d).frame(width: 37, height: 37).background(.black, in: Circle())
        }
    }
    .padding()
}

#Preview("Island A, expanded") {
    VStack(spacing: 12) {
        ForEach(ActivityPreview.phases, id: \.0) { _, d in
            FlightActivityArcExpanded(d)
                .frame(width: 380, height: 160)
                .background(.black, in: RoundedRectangle(cornerRadius: 46, style: .continuous))
        }
    }
    .padding()
    .environment(\.activityFrozenClock, true)
}
