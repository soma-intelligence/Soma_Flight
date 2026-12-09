import SwiftUI

// Lock Screen A "Night map" (FL-32, approved mockup): the FL-29 card with the arc moved up, the two
// times in the footer around the gate pill, and the delay pill in the delay colour. 14 pt margins.

/// The night map without the route: a graticule bent like a globe seen from above and two land masses.
struct NightMapBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ActivityPalette.map))
            var grid = Path()
            for i in 1...4 {
                let y = h * CGFloat(i) / 4.6
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addQuadCurve(to: CGPoint(x: w, y: y - h * 0.06), control: CGPoint(x: w / 2, y: y - h * 0.16))
            }
            for i in 0...6 {
                let x = w * (CGFloat(i) + 0.5) / 6.5
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addQuadCurve(to: CGPoint(x: x - w * 0.02, y: h), control: CGPoint(x: x + w * 0.04, y: h / 2))
            }
            ctx.stroke(grid, with: .color(ActivityPalette.mapLine), lineWidth: 1)
            var land = Path()
            land.move(to: CGPoint(x: 0, y: h * 0.82))
            land.addCurve(to: CGPoint(x: w * 0.36, y: h), control1: CGPoint(x: w * 0.12, y: h * 0.62),
                          control2: CGPoint(x: w * 0.3, y: h * 0.7))
            land.addLine(to: CGPoint(x: 0, y: h)); land.closeSubpath()
            land.move(to: CGPoint(x: w * 0.66, y: h))
            land.addCurve(to: CGPoint(x: w, y: h * 0.74), control1: CGPoint(x: w * 0.72, y: h * 0.7),
                          control2: CGPoint(x: w * 0.88, y: h * 0.66))
            land.addLine(to: CGPoint(x: w, y: h)); land.closeSubpath()
            ctx.fill(land, with: .color(ActivityPalette.mapLand))
        }
        .accessibilityHidden(true)
    }
}

/// The phase tile: the glyph in a rounded square, tinted gate yellow before take-off.
struct NightMapTile: View {
    let display: FlightActivityDisplay

    var body: some View {
        let gate = display.phase.isBeforeDeparture
        let tint = gate ? ActivityPalette.gate : ActivityPalette.primary
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(tint.opacity(gate ? 0.2 : 0.14))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(tint.opacity(gate ? 0.5 : 0.22), lineWidth: 1))
            .overlay {
                Image(systemName: display.phaseSymbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(display.phase == .airborne ? ActivityPalette.plane : tint)
                    .modifier(PhaseReplace(symbol: display.phaseSymbol))
            }
            .frame(width: 40, height: 40)
            .activityAnimation(ActivityMotion.text, value: gate)
            .accessibilityHidden(true)
    }
}

/// `symbolEffect(.replace)` on a phase change, a fade with Reduce Motion, nothing on Always-On.
struct PhaseReplace: ViewModifier {
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var symbol: String

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .animation(dimmed ? nil : (reduceMotion ? ActivityMotion.fade : ActivityMotion.text), value: symbol)
    }
}

public struct FlightActivityNightMapCard: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    static let sub = Color(hex: 0xC3C8D2)

    public var body: some View {
        ZStack(alignment: .topLeading) {
            NightMapBackdrop()
            ActivityRouteArc(display, geometry: .nightMap, flown: 3.5, rest: 2, plane: 24)
            LinearGradient(stops: [.init(color: Color(red: 5 / 255, green: 7 / 255, blue: 12 / 255).opacity(0.92), location: 0),
                                   .init(color: .clear, location: 0.62)],
                           startPoint: .top, endPoint: .bottom)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 10) {
                    NightMapTile(display: display)
                    VStack(alignment: .leading, spacing: 2) {
                        title
                            .font(.system(size: 26, weight: .bold).monospacedDigit())
                            .foregroundStyle(display.countdownColor)
                        Text(ui: display.nightMapSubtitle)
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Self.sub)
                            .activityNumeric(display.nightMapSubtitle)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    Spacer(minLength: 6)
                    FlightActivityPills(display: display, height: 24)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                footer
            }
            .padding(14)
        }
        .frame(height: 160)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenSummary)
    }

    @ViewBuilder private var title: some View {
        if display.countdownRuns {
            ActivityCountdown(display)
        } else {
            Text(ui: display.nightMapTitle).activityNumeric(display.nightMapTitle)
        }
    }

    @ViewBuilder private var footer: some View {
        if let note = display.staleNote {
            Label { Text(ui: note) } icon: { Image(systemName: "clock.badge.exclamationmark") }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ActivityPalette.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            ZStack {
                HStack {
                    Text(verbatim: "\(display.attributes.originIata) \(display.departureTime)")
                        .activityNumeric(display.departureTime)
                    Spacer()
                    Text(verbatim: "\(display.attributes.destinationIata) \(display.arrivalTime)")
                        .activityNumeric(display.arrivalTime)
                }
                if let gate = display.currentGate {
                    ActivityGatePill(gate, changedFrom: display.changedGate, size: 12)
                }
            }
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(Self.sub)
            .lineLimit(1)
        }
    }
}

#Preview("Lock Screen A, night map") {
    VStack(spacing: 12) {
        ForEach(ActivityPreview.phases, id: \.0) { _, d in
            FlightActivityNightMapCard(d)
                .frame(width: 380)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
    .padding()
    .environment(\.activityFrozenClock, true)
}
