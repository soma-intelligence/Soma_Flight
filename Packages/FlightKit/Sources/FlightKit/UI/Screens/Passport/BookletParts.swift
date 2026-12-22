import CoreLocation
import SwiftUI

// What the year's passport is made of: the paper and its printing, the type, the world drawn four ways. All of
// it is drawn here, in points of a leaf (`Booklet.leaf`), and scaled as one piece.

/// Sizes, inks and type of the booklet.
enum Booklet {
    /// One leaf, spine at its left. A spread is two of them turned a quarter: 555 wide, 744 high.
    static let leaf = CGSize(width: 372, height: 555)
    static let margin: CGFloat = 27
    static let lavender = Color(red: 0xCB / 255, green: 0xB5 / 255, blue: 0xFF / 255)
    static let faint = Color.white.opacity(0.58)
    static let hairline = Color.white.opacity(0.16)
    static let paperTop = Color(red: 0x3D / 255, green: 0x25 / 255, blue: 0x78 / 255)
    static let paperMid = Color(red: 0x26 / 255, green: 0x14 / 255, blue: 0x50 / 255)
    static let paperBottom = Color(red: 0x0F / 255, green: 0x04 / 255, blue: 0x20 / 255)
    static let paper = LinearGradient(stops: [.init(color: paperTop, location: 0), .init(color: paperMid, location: 0.5),
                                              .init(color: paperBottom, location: 1)], startPoint: .top, endPoint: .bottom)

    /// The narrow face of the printed labels and figures.
    static func type(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }
    /// The typed lines.
    static func typed(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .monospaced) }
}

/// A leaf's outline: the paper swells beside the spine and lies flat towards the round corners. The spine is
/// on the edge given.
struct LeafShape: Shape {
    enum Spine { case left, top, bottom }
    var spine: Spine = .left

    func path(in rect: CGRect) -> Path {
        let upright = spine == .left
        let w = upright ? rect.width : rect.height, h = upright ? rect.height : rect.width
        let k = w / Booklet.leaf.width, c = 27 * k
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 8 * k))
        p.addCurve(to: CGPoint(x: 50 * k, y: 0), control1: CGPoint(x: 16 * k, y: 7 * k), control2: CGPoint(x: 28 * k, y: 0))
        p.addCurve(to: CGPoint(x: 190 * k, y: 3 * k), control1: CGPoint(x: 95 * k, y: 0), control2: CGPoint(x: 135 * k, y: 3 * k))
        p.addLine(to: CGPoint(x: w - c, y: 3 * k))
        p.addQuadCurve(to: CGPoint(x: w, y: 3 * k + c), control: CGPoint(x: w - 2 * k, y: 4 * k))
        p.addLine(to: CGPoint(x: w, y: h - 3 * k - c))
        p.addQuadCurve(to: CGPoint(x: w - c, y: h - 3 * k), control: CGPoint(x: w - 2 * k, y: h - 4 * k))
        p.addLine(to: CGPoint(x: 190 * k, y: h - 3 * k))
        p.addCurve(to: CGPoint(x: 50 * k, y: h), control1: CGPoint(x: 135 * k, y: h - 3 * k), control2: CGPoint(x: 95 * k, y: h))
        p.addCurve(to: CGPoint(x: 0, y: h - 8 * k), control1: CGPoint(x: 28 * k, y: h), control2: CGPoint(x: 16 * k, y: h - 7 * k))
        p.closeSubpath()
        switch spine {
        case .left: return p.offsetBy(dx: rect.minX, dy: rect.minY)
        // A quarter turn puts the spine on top; the other way, at the bottom.
        case .top: return p.applying(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: rect.maxX, ty: rect.minY))
        case .bottom: return p.applying(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: rect.minX, ty: rect.maxY))
        }
    }
}

// MARK: - Printing

/// The fine lines under a page's figures, a different figure on each page.
struct SecurityPrint: View {
    enum Figure { case waves, rings, lattice, contours, grid }
    var figure: Figure
    var ink: Color = .white.opacity(0.055)

    var body: some View {
        Canvas { ctx, size in ctx.stroke(Self.path(figure, in: size), with: .color(ink), lineWidth: 0.6) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    static func path(_ figure: Figure, in size: CGSize) -> Path {
        var p = Path()
        let w = size.width, h = size.height
        switch figure {
        case .waves:
            for i in 0..<Int(h / 9) + 4 {
                line(&p, from: 0, to: w, step: 5) { x in
                    let t = x / w
                    return CGFloat(i) * 9 + 11 * (0.5 + 0.5 * sin(t * 6.9 + 0.6)) * sin(t * 15.7 + CGFloat(i) * 0.09)
                }
            }
        case .rings:
            for i in 1..<34 {
                let r = CGFloat(i) * 13
                p.addEllipse(in: CGRect(x: w * 0.47 - r, y: h * 0.5 - r, width: 2 * r, height: 2 * r))
            }
        case .lattice:
            for i in 0..<26 {
                line(&p, from: 0, to: w, step: 6) { x in CGFloat(i) * 32 - 120 + x * 0.9 + 9 * sin(x / w * 9) }
                line(&p, from: 0, to: w, step: 6) { x in CGFloat(i) * 32 - 60 - x * 0.9 + h * 0.5 + 9 * sin(x / w * 9 + 2) }
            }
        case .contours:
            for (cx, cy, n) in [(0.18, 0.2, 9), (0.82, 0.55, 12), (0.3, 0.86, 10)] as [(CGFloat, CGFloat, Int)] {
                for i in 1...n {
                    let r = CGFloat(i) * 15
                    var first = true
                    for a in stride(from: 0.0, through: 2 * .pi, by: .pi / 40) {
                        let wobble = 1 + 0.13 * sin(3 * a + Double(i) * 0.35) + 0.07 * sin(5 * a + Double(cx) * 9)
                        let at = CGPoint(x: w * cx + r * cos(a) * wobble * 1.25, y: h * cy + r * sin(a) * wobble)
                        first ? p.move(to: at) : p.addLine(to: at)
                        first = false
                    }
                }
            }
        case .grid:
            for x in stride(from: 0, through: w, by: 26) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h)) }
            for y in stride(from: 0, through: h, by: 26) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y)) }
        }
        return p
    }

    private static func line(_ p: inout Path, from: CGFloat, to: CGFloat, step: CGFloat, y: (CGFloat) -> CGFloat) {
        p.move(to: CGPoint(x: from, y: y(from)))
        for x in stride(from: from + step, through: to + step, by: step) { p.addLine(to: CGPoint(x: x, y: y(x))) }
    }
}

/// The app's name punched in dots at the foot of a page, like a passport's perforated number.
struct PunchedName: View {
    var size: CGFloat = 30

    var body: some View {
        Text(verbatim: YearInReviewFacts.brand)
            .font(.system(size: size, weight: .bold))
            .tracking(4)
            .fixedSize()
            .hidden()
            .overlay {
                Canvas { ctx, area in
                    var dots = Path()
                    for y in stride(from: 1.4, to: area.height, by: 3.1) {
                        for x in stride(from: 1.4, to: area.width, by: 3.1) {
                            dots.addEllipse(in: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5))
                        }
                    }
                    ctx.fill(dots, with: .color(.white.opacity(0.4)))
                }
                .mask { Text(verbatim: YearInReviewFacts.brand).font(.system(size: size, weight: .bold)).tracking(4).fixedSize() }
            }
            .accessibilityHidden(true)
    }
}

/// The small emblem of a passport with a chip: a box, a ring and a line through it.
struct ChipMark: View {
    var color: Color
    var width: CGFloat = 16

    var body: some View {
        Canvas { ctx, s in
            let r = s.height * 0.27, c = CGPoint(x: s.width / 2, y: s.height / 2)
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .color(color))
            ctx.blendMode = .destinationOut
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.35, y: c.y - r * 1.35, width: r * 2.7, height: r * 2.7)), with: .color(.black))
            for x in [0, c.x + r * 1.2] {
                ctx.fill(Path(CGRect(x: x, y: c.y - s.height * 0.05, width: c.x - r * 1.2, height: s.height * 0.1)), with: .color(.black))
            }
            ctx.blendMode = .normal
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.85, y: c.y - r * 0.85, width: r * 1.7, height: r * 1.7)), with: .color(color))
        }
        .compositingGroup()
        .frame(width: width, height: width * 0.62)
        .accessibilityHidden(true)
    }
}

// MARK: - The world

/// The world flat, as thin rules from pink to sea green, with the year's routes over it.
struct RuledWorld: View {
    var routes: [YearInReview.Route]
    var lookup: (String) -> Airport?
    @Environment(\.artProgress) private var progress
    static let inks = [Color(red: 0.93, green: 0.62, blue: 0.80), Color(red: 0.62, green: 0.48, blue: 0.96),
                       Color(red: 0.47, green: 0.83, blue: 0.80)]

    var body: some View {
        let ends = Self.ends(routes, lookup)
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            ZStack {
                Canvas { ctx, size in
                    ctx.clip(to: Path(RouteMap.land(in: rect)), style: FillStyle(eoFill: true))
                    var rules = Path()
                    for y in stride(from: 0, through: size.height, by: 2.7) {
                        rules.move(to: CGPoint(x: 0, y: y)); rules.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    ctx.stroke(rules, with: .linearGradient(Gradient(colors: Self.inks.map { $0.opacity(0.62) }), startPoint: .zero,
                                                            endPoint: CGPoint(x: size.width, y: size.height * 0.4)), lineWidth: 1)
                }
                RouteArcs(ends: ends).trim(from: 0, to: progress)
                    .stroke(Color(red: 0.90, green: 0.85, blue: 1), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                AirportDots(ends: ends, radius: 2.8).fill(.white).opacity(progress)
            }
        }
        .aspectRatio(1 / RouteMap.aspect, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// Longitude and latitude of each route's ends.
    static func ends(_ routes: [YearInReview.Route], _ lookup: (String) -> Airport?) -> [[CGPoint]] {
        routes.compactMap { r in
            guard let a = lookup(r.originIcao), let b = lookup(r.destinationIcao) else { return nil }
            return [CGPoint(x: a.lon, y: a.lat), CGPoint(x: b.lon, y: b.lat)]
        }
    }
}

struct RouteArcs: Shape {
    var ends: [[CGPoint]]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for e in ends {
            path.addPath(Path(RouteMap.arc(RouteMap.runs(CLLocationCoordinate2D(latitude: e[0].y, longitude: e[0].x),
                                                         CLLocationCoordinate2D(latitude: e[1].y, longitude: e[1].x)), in: rect)))
        }
        return path
    }
}

struct AirportDots: Shape {
    var ends: [[CGPoint]]
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for p in Set(ends.joined().map { [$0.x, $0.y] }) {
            let c = RouteMap.point(lon: p[0], lat: p[1], in: rect)
            path.addEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius))
        }
        return path
    }
}

/// The world as a globe turned to `centre`, coastlines and grid in hairlines, with the distance flown as a
/// ring around it: a full turn is once around the Earth, what is left over runs on top.
struct LapsGlobe: View {
    var laps: Double
    var centre: CLLocationCoordinate2D
    @Environment(\.artProgress) private var progress

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width / 2.36, geo.size.height / 2)
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                orbit(1).stroke(.white.opacity(0.13), lineWidth: 3)
                Canvas { ctx, _ in
                    ctx.stroke(Self.graticule(r, c, centre), with: .color(.white.opacity(0.09)), lineWidth: 0.6)
                    ctx.stroke(Self.coasts(r, c, centre), with: .color(.white.opacity(0.42)), lineWidth: 0.9)
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.3)), lineWidth: 0.9)
                }
                orbit(min(1, laps)).trim(from: 0, to: progress)
                    .stroke(Booklet.lavender.opacity(laps > 1 ? 0.55 : 1), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                if laps > 1 {
                    orbit(Self.rest(laps)).trim(from: 0, to: progress)
                        .stroke(Booklet.lavender, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                }
                ForEach([0, laps > 1 ? Self.rest(laps) : laps], id: \.self) { at in
                    Circle().fill(Booklet.lavender).stroke(Booklet.paperMid.opacity(0.8), lineWidth: 2.5).frame(width: 14, height: 14)
                        .position(Orbit.point(at, in: geo.size))
                        .opacity(progress)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// What is left after the whole laps, never quite nothing.
    static func rest(_ laps: Double) -> Double { max(0.02, laps.truncatingRemainder(dividingBy: 1)) }

    private func orbit(_ share: Double) -> Orbit { Orbit(share: share) }

    private struct Orbit: Shape {
        var share: Double

        /// `at` 0 to 1 around the ring, from its left end across the front.
        static func point(_ at: Double, in size: CGSize) -> CGPoint {
            let a = (168 - 360 * at) * .pi / 180, tilt = 21.0 * .pi / 180
            let rx = min(size.width / 2, size.height / 2 * 1.18) - 4, ry = rx * 0.24
            let x = rx * cos(a), y = ry * sin(a)
            return CGPoint(x: size.width / 2 + x * cos(tilt) - y * sin(tilt), y: size.height / 2 + x * sin(tilt) + y * cos(tilt))
        }

        func path(in rect: CGRect) -> Path {
            var p = Path()
            let n = max(2, Int(120 * share))
            for i in 0...n {
                let at = Self.point(share * Double(i) / Double(n), in: rect.size)
                i == 0 ? p.move(to: at) : p.addLine(to: at)
            }
            return p
        }
    }

    /// A point of the near side, nil past the edge.
    private static func project(_ lon: Double, _ lat: Double, _ r: CGFloat, _ c: CGPoint, _ at: CLLocationCoordinate2D) -> CGPoint? {
        let k = Double.pi / 180, l = (lon - at.longitude) * k, p = lat * k, p0 = at.latitude * k
        guard sin(p0) * sin(p) + cos(p0) * cos(p) * cos(l) > 0 else { return nil }
        let x = cos(p) * sin(l), y = cos(p0) * sin(p) - sin(p0) * cos(p) * cos(l), tilt = -14 * k
        return CGPoint(x: c.x + r * CGFloat(x * cos(tilt) + y * sin(tilt)), y: c.y - r * CGFloat(-x * sin(tilt) + y * cos(tilt)))
    }

    private static func trace(_ p: inout Path, _ points: some Sequence<(Double, Double)>, _ r: CGFloat, _ c: CGPoint, _ at: CLLocationCoordinate2D) {
        var down = false
        for (lon, lat) in points {
            guard let q = project(lon, lat, r, c, at) else { down = false; continue }
            down ? p.addLine(to: q) : p.move(to: q)
            down = true
        }
    }

    private static func coasts(_ r: CGFloat, _ c: CGPoint, _ at: CLLocationCoordinate2D) -> Path {
        var p = Path()
        for ring in WorldLand.shared.rings { trace(&p, ring.map { (Double($0.x), Double($0.y)) }, r, c, at) }
        return p
    }

    private static func graticule(_ r: CGFloat, _ c: CGPoint, _ at: CLLocationCoordinate2D) -> Path {
        var p = Path()
        for lon in stride(from: -180.0, to: 180, by: 30) { trace(&p, stride(from: -90.0, through: 90, by: 5).map { (lon, $0) }, r, c, at) }
        for lat in stride(from: -60.0, through: 60, by: 30) { trace(&p, stride(from: -180.0, through: 180, by: 5).map { ($0, lat) }, r, c, at) }
        return p
    }
}

extension EnvironmentValues {
    /// How far a page's drawing is drawn, 0 to 1; a shared image shows it finished.
    @Entry var artProgress: Double = 1
}
