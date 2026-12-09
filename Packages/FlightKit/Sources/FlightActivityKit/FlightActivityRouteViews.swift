import SwiftUI

// The route look of the Live Activity (FL-29): a night map with the route arc and the plane, the
// progress drawn along the island's edge, and a headline that follows the phase of the flight.

extension ActivityPalette {
    /// The night map behind the route.
    static let map = Color(hex: 0x05070C)
    static let mapLine = Color(hex: 0x16233A)
    static let mapLand = Color(hex: 0x0D1729)
    static let route = Color(hex: 0x3B82F6)
    static let plane = Color(hex: 0xF5B544)
}

// MARK: - Phase headline

/// What the big line says, by phase: the gate before take-off, the time left in the air, the arrival
/// gate once down.
public struct FlightActivityHeadline: Sendable, Hashable {
    public var symbol: String
    public var title: String
    public var subtitle: String
    /// The tile is tinted gate yellow before departure.
    public var gateTile: Bool

    public init(_ d: FlightActivityDisplay) {
        let dest = d.attributes.destinationIata
        let origin = d.attributes.originIata
        switch d.state.status {
        case .canceled:
            self.init(symbol: "xmark", title: "Canceled", subtitle: "\(origin) to \(dest)", gateTile: false)
        case .diverted:
            self.init(symbol: "arrow.triangle.branch", title: "Diverted", subtitle: String(localized: "Was going to \(dest)", bundle: .main), gateTile: false)
        case .landed, .arrived:
            let gate = d.state.gateDestination.map { "Gate \($0)" }
            self.init(symbol: "airplane.arrival", title: d.state.status == .landed ? "Landed" : "Arrived",
                      subtitle: [dest, gate].compactMap { $0 }.joined(separator: ", "), gateTile: false)
        case .departed, .enRoute:
            let left = d.minutesLeft.map { FlightActivityDisplay.duration(minutes: $0) } ?? d.arrivalTime
            self.init(symbol: "airplane", title: left, subtitle: String(localized: "to \(dest), lands \(d.arrivalTime)", bundle: .main), gateTile: false)
        case .scheduled, .unknown:
            let leaves = d.minutesToDeparture.map { $0 > 0 ? String(localized: "Departs in \(FlightActivityDisplay.duration(minutes: $0))", bundle: .main) : "Departing" }
                ?? "Departs"
            if let gate = d.state.gateOrigin {
                self.init(symbol: "door.left.hand.open", title: "Gate \(gate)",
                          subtitle: "\(leaves), \(d.departureTime)", gateTile: true)
            } else {
                self.init(symbol: "airplane.departure", title: d.departureTime,
                          subtitle: "\(leaves), \(origin) to \(dest)", gateTile: false)
            }
        }
    }

    init(symbol: String, title: String, subtitle: String, gateTile: Bool) {
        self.symbol = symbol; self.title = title; self.subtitle = subtitle; self.gateTile = gateTile
    }
}

extension FlightActivityDisplay {
    /// Minutes until the best arrival, while in the air.
    var minutesLeft: Int? {
        guard isAirborne, let inn = state.estimatedIn else { return nil }
        return max(0, Int((inn.timeIntervalSince(now ?? .now) / 60).rounded()))
    }

    var minutesToDeparture: Int? {
        guard let out = state.estimatedOut else { return nil }
        return Int((out.timeIntervalSince(now ?? .now) / 60).rounded())
    }

    /// "+25" when 15 minutes or more late, nil otherwise (the pill then shows a check).
    var delayBadge: String? {
        let d: Duration? = isPastDeparture ? (arrivalDelay ?? departureDelay) : departureDelay
        guard let d else { return nil }
        let m = DelayLevel.wholeMinutes(d)
        return m >= 15 ? "+\(m)" : nil
    }

    /// Edge and route colour: the app's blue when on time, else the delay colour.
    var routeColor: Color { level == .onTime ? ActivityPalette.route : levelColor }
}

// MARK: - Map

/// The night map: a graticule, two land masses, the arc from origin to destination, flown part solid,
/// the rest dashed, the plane where the flight is now.
public struct FlightActivityRouteMap: View {
    let display: FlightActivityDisplay
    var showCodes: Bool
    /// Keeps the arc in the lower part, under a headline that takes the top half (the island).
    var low: Bool

    public init(_ display: FlightActivityDisplay, showCodes: Bool = true, low: Bool = false) {
        self.display = display; self.showCodes = showCodes; self.low = low
    }

    public var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ActivityPalette.map))

            // Graticule: bent lines, as on a globe seen from above.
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

            // Land under each end.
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

            // The route.
            let a = CGPoint(x: w * 0.12, y: h * (low ? 0.92 : 0.7))
            let b = CGPoint(x: w * 0.88, y: h * (low ? 0.9 : 0.66))
            let c = CGPoint(x: w * 0.5, y: h * (low ? 0.5 : 0.24))
            var arc = Path(); arc.move(to: a); arc.addQuadCurve(to: b, control: c)
            let p = CGFloat(display.progress)
            let color = display.routeColor
            let dimmed = display.state.status == .canceled
            ctx.stroke(arc.trimmedPath(from: p, to: 1), with: .color(color.opacity(0.5)),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))
            if p > 0 {
                ctx.stroke(arc.trimmedPath(from: 0, to: p), with: .color(color.opacity(dimmed ? 0.4 : 1)),
                           style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: a.x - 4, y: a.y - 4, width: 8, height: 8)), with: .color(.white))
            ctx.stroke(Path(ellipseIn: CGRect(x: b.x - 4, y: b.y - 4, width: 8, height: 8)), with: .color(.white), lineWidth: 2)

            // The plane, pointing along the arc.
            func point(_ t: CGFloat) -> CGPoint {
                let u = 1 - t
                return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
            }
            let t = min(max(p, 0.001), 0.999)
            let here = point(t), ahead = point(min(1, t + 0.01))
            let angle = atan2(ahead.y - here.y, ahead.x - here.x)
            var plane = Path()
            plane.move(to: CGPoint(x: 11, y: 0)); plane.addLine(to: CGPoint(x: -8, y: -7))
            plane.addLine(to: CGPoint(x: -4, y: 0)); plane.addLine(to: CGPoint(x: -8, y: 7)); plane.closeSubpath()
            let placed = plane.applying(CGAffineTransform(rotationAngle: angle)
                .concatenating(CGAffineTransform(translationX: here.x, y: here.y)))
            ctx.fill(placed, with: .color(dimmed ? ActivityPalette.secondary : ActivityPalette.plane))

            if showCodes {
                let font = Font.system(size: 11, weight: .semibold)
                ctx.draw(Text(verbatim: display.attributes.originIata).font(font).foregroundStyle(ActivityPalette.secondary),
                         at: CGPoint(x: a.x, y: a.y + 12))
                ctx.draw(Text(verbatim: display.attributes.destinationIata).font(font).foregroundStyle(ActivityPalette.secondary),
                         at: CGPoint(x: b.x, y: b.y + 12))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Edge progress

/// A rounded rectangle traced clockwise from the middle of its top edge, so `trim(0, p)` grows like the
/// reference: from the top centre round to the right.
struct TopCentreRoundedRect: Shape {
    var radius: CGFloat

    func path(in r: CGRect) -> Path {
        let rad = min(radius, r.height / 2, r.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - rad, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX - rad, y: r.minY + rad), radius: rad, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - rad))
        p.addArc(center: CGPoint(x: r.maxX - rad, y: r.maxY - rad), radius: rad, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + rad, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + rad, y: r.maxY - rad), radius: rad, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
        p.addArc(center: CGPoint(x: r.minX + rad, y: r.minY + rad), radius: rad, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

struct FlightActivityEdgeProgress: View {
    let display: FlightActivityDisplay
    var radius: CGFloat
    var lineWidth: CGFloat = 5

    var body: some View {
        let shape = TopCentreRoundedRect(radius: radius)
        ZStack {
            shape.stroke(ActivityPalette.track.opacity(0.6), lineWidth: lineWidth)
            shape.trim(from: 0, to: display.progress)
                .stroke(display.routeColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

// MARK: - Pieces

struct FlightActivityTile: View {
    let headline: FlightActivityHeadline
    var size: CGFloat

    var body: some View {
        let tint = headline.gateTile ? ActivityPalette.gate : ActivityPalette.primary
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(tint.opacity(headline.gateTile ? 0.2 : 0.14))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(tint.opacity(headline.gateTile ? 0.5 : 0.25), lineWidth: 1))
            .overlay(Image(systemName: headline.symbol).font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(tint))
            .frame(width: size, height: size)
    }
}

struct FlightActivityPills: View {
    let display: FlightActivityDisplay
    var height: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: display.ident)
                .padding(.horizontal, height * 0.32)
                .frame(height: height)
                .background(Capsule().fill(ActivityPalette.pill))
                .foregroundStyle(ActivityPalette.primary.opacity(0.9))
            Group {
                if let badge = display.delayBadge {
                    Text(verbatim: badge).padding(.horizontal, height * 0.3)
                } else if display.state.status == .canceled {
                    Image(systemName: "xmark").frame(width: height)
                } else {
                    Image(systemName: "checkmark").frame(width: height)
                }
            }
            .frame(minWidth: height, minHeight: height)
            .background(Capsule().fill(display.levelColor))
            .foregroundStyle(Color.black.opacity(0.75))
        }
        .font(.system(size: height * 0.44, weight: .semibold).monospacedDigit())
        .lineLimit(1)
    }
}

struct FlightActivityHeadlineView: View {
    let headline: FlightActivityHeadline
    var titleSize: CGFloat
    var tile: CGFloat

    var body: some View {
        HStack(spacing: 10) {
            FlightActivityTile(headline: headline, size: tile)
            VStack(alignment: .leading, spacing: 2) {
                Text(ui: headline.title)
                    .activityFont(titleSize, .semibold, relativeTo: .title, digits: true)
                    .foregroundStyle(ActivityPalette.primary)
                Text(ui: headline.subtitle)
                    .activityFont(titleSize * 0.4, .medium, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(Color(hex: 0xC3C8D2))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Expanded island

/// The whole expanded island in one view, placed in the bottom region with no margins so the map and
/// the edge progress run under the camera area as well.
public struct FlightActivityRouteExpanded: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        let headline = FlightActivityHeadline(display)
        ZStack(alignment: .topLeading) {
            FlightActivityRouteMap(display, showCodes: false, low: true)
            LinearGradient(colors: [ActivityPalette.map.opacity(0.85), .clear], startPoint: .top, endPoint: .center)
            HStack(alignment: .top) {
                FlightActivityHeadlineView(headline: headline, titleSize: 26, tile: 38)
                Spacer(minLength: 8)
                FlightActivityPills(display: display, height: 24)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            FlightActivityEdgeProgress(display: display, radius: 30, lineWidth: 4)
        }
        .frame(height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        // iOS hides about 12 pt at the bottom of the region: keep the drawing above it.
        .padding(.bottom, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenSummary)
    }
}

// MARK: - Compact and minimal

public struct FlightActivityRouteCompactLeading: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        let headline = FlightActivityHeadline(display)
        HStack(spacing: 4) {
            Image(systemName: headline.symbol).foregroundStyle(display.routeColor)
            Text(ui: display.isAirborne ? headline.title : display.attributes.destinationIata)
                .foregroundStyle(ActivityPalette.primary)
        }
        .activityFont(14, .semibold, relativeTo: .subheadline, digits: true)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenSummary)
    }
}

public struct FlightActivityRouteCompactTrailing: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        Group {
            if display.state.status == .canceled || display.state.status == .diverted {
                Text(ui: display.shortStatus).foregroundStyle(display.levelColor)
            } else if let badge = display.delayBadge, !display.state.isFinal {
                Text(verbatim: badge).foregroundStyle(display.levelColor)
            } else if !display.isPastDeparture, let gate = display.state.gateOrigin {
                Text(verbatim: gate).foregroundStyle(ActivityPalette.gate)
            } else {
                Text(ui: display.compactTime).foregroundStyle(display.statusColor)
            }
        }
        .activityFont(14, .semibold, relativeTo: .subheadline, digits: true)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// Minimal: the progress ring around the yellow plane.
public struct FlightActivityRouteMinimal: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        ZStack {
            Circle().stroke(ActivityPalette.track, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: display.progress)
                .stroke(display.routeColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "airplane")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(ActivityPalette.plane)
        }
        .frame(width: 22, height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenSummary)
    }
}

// MARK: - Lock screen

public struct FlightActivityRouteLockScreen: View {
    let display: FlightActivityDisplay
    public init(_ display: FlightActivityDisplay) { self.display = display }

    public var body: some View {
        let headline = FlightActivityHeadline(display)
        ZStack(alignment: .topLeading) {
            FlightActivityRouteMap(display, showCodes: false)
            LinearGradient(colors: [ActivityPalette.map.opacity(0.9), .clear], startPoint: .top, endPoint: .center)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    FlightActivityHeadlineView(headline: headline, titleSize: 26, tile: 40)
                    Spacer(minLength: 8)
                    FlightActivityPills(display: display, height: 24)
                }
                Spacer()
                HStack {
                    Text(verbatim: "\(display.attributes.originIata) \(display.departureTime)")
                    Spacer()
                    Text(verbatim: "\(display.attributes.destinationIata) \(display.arrivalTime)")
                }
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(Color(hex: 0xC3C8D2))
                if let note = display.staleNote {
                    Label { Text(ui: note) } icon: { Image(systemName: "clock.badge.exclamationmark") }
                        .activityFont(12, relativeTo: .footnote)
                        .foregroundStyle(ActivityPalette.secondary)
                        .lineLimit(1)
                        .padding(.top, 4)
                }
            }
            .padding(16)
        }
        .frame(height: 160)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spokenSummary)
    }
}
