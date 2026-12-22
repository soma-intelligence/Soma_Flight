import CoreLocation
import SwiftUI

// The drawings of the year's booklet: line art in amber and warm white on ink, one per page. Each one draws
// itself from `progress` 0 to 1, once, when its page lands; a shared image always shows it finished.

extension EnvironmentValues {
    /// How far a page's drawing is drawn, 0 to 1.
    @Entry var artProgress: Double = 1
}

// MARK: - The world

/// Land or sea, by longitude and latitude, read from a small bitmap of `WorldLand` made once: asking the
/// outline itself for thousands of dots took tens of milliseconds on every page.
struct LandMask: Sendable {
    static let shared = LandMask()
    static let perDegree = 4
    private let width = 360 * perDegree, height = 180 * perDegree
    private let pixels: [UInt8]

    init(rings: [[CGPoint]] = WorldLand.shared.rings) {
        let w = width, h = height
        var bytes = [UInt8](repeating: 0, count: w * h)
        bytes.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return }
            ctx.setFillColor(gray: 1, alpha: 1)
            // The context's first row is its top: latitude grows upwards, as in the context.
            for ring in rings {
                guard let first = ring.first else { continue }
                func at(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x + 180) * CGFloat(Self.perDegree), y: (p.y + 90) * CGFloat(Self.perDegree)) }
                ctx.move(to: at(first))
                for p in ring.dropFirst() { ctx.addLine(to: at(p)) }
                ctx.closePath()
            }
            ctx.fillPath(using: .evenOdd)
        }
        pixels = bytes
    }

    func isLand(lon: Double, lat: Double) -> Bool {
        let x = Int((lon + 180) * Double(Self.perDegree)), y = height - 1 - Int((lat + 90) * Double(Self.perDegree))
        guard (0..<width).contains(x), (0..<height).contains(y) else { return false }
        return pixels[y * width + x] > 127
    }
}

/// The routes as amber great-circle arcs over a world drawn in dots, the airports as small rings. The map
/// closes in on the routes: a year inside Europe does not draw the Pacific.
struct RouteArt: View {
    var routes: [YearInReview.Route]
    var lookup: (String) -> Airport?
    @Environment(\.artProgress) private var progress
    /// Spacing of the dotted land, in points.
    static let pitch: CGFloat = 4.6

    var body: some View {
        let ends = routes.compactMap { r in lookup(r.originIcao).flatMap { a in lookup(r.destinationIcao).map { (a, $0) } } }
        GeometryReader { geo in
            let frame = CGRect(origin: .zero, size: geo.size)
            let world = Self.world(ends, in: frame)
            ZStack {
                Canvas { ctx, size in ctx.fill(Self.dots(world, size: size), with: .color(YearInReviewCard.ink.opacity(0.22))) }
                Arcs(ends: ends.map { [CGPoint(x: $0.0.lon, y: $0.0.lat), CGPoint(x: $0.1.lon, y: $0.1.lat)] }, world: world)
                    .trim(from: 0, to: progress)
                    .stroke(YearInReviewCard.gold, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                Canvas { ctx, _ in
                    var seen: Set<String> = []
                    for a in ends.flatMap({ [$0.0, $0.1] }) where seen.insert(a.id).inserted {
                        let p = RouteMap.point(lon: a.lon, lat: a.lat, in: world)
                        let ring = Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
                        ctx.fill(ring, with: .color(YearInReviewCard.paper))
                        ctx.stroke(ring, with: .color(YearInReviewCard.ink), lineWidth: 1.1)
                    }
                }
                .opacity(progress)
            }
            // The world runs out of the frame when it is closed in on: it fades instead of being cut.
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.09),
                                       .init(color: .black, location: 0.91), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .accessibilityHidden(true)
    }

    /// Where the whole world map sits so that the routes fill `frame`: never smaller than the frame's width,
    /// nor closer than four times that.
    static func world(_ ends: [(Airport, Airport)], in frame: CGRect) -> CGRect {
        let whole = CGRect(x: 0, y: 0, width: frame.width, height: frame.width * RouteMap.aspect)
        var box = CGRect.null
        for (a, b) in ends {
            let runs = RouteMap.runs(CLLocationCoordinate2D(latitude: a.lat, longitude: a.lon),
                                     CLLocationCoordinate2D(latitude: b.lat, longitude: b.lon), segments: 24)
            box = box.union(RouteMap.arc(runs, in: whole).boundingBoxOfPath)
        }
        guard !box.isNull else { return whole.offsetBy(dx: frame.minX, dy: frame.midY - whole.midY) }
        let room = frame.insetBy(dx: 22, dy: 34)
        let zoom = min(4, max(1, min(room.width / max(box.width, 1), room.height / max(box.height, 1))))
        var world = CGRect(x: frame.midX - box.midX * zoom, y: frame.midY - box.midY * zoom,
                           width: whole.width * zoom, height: whole.height * zoom)
        // No empty band beside the world's own edges.
        world.origin.x = min(frame.minX, max(frame.maxX - world.width, world.origin.x))
        return world
    }

    private static func dots(_ world: CGRect, size: CGSize) -> Path {
        var dots = Path()
        let mask = LandMask.shared
        for y in stride(from: pitch / 2, to: size.height, by: pitch) {
            let lat = RouteMap.north - Double((y - world.minY) / world.height) * (RouteMap.north - RouteMap.south)
            guard lat < RouteMap.north, lat > RouteMap.south else { continue }
            for x in stride(from: pitch / 2, to: size.width, by: pitch) {
                let lon = Double((x - world.minX) / world.width) * 360 - 180
                if mask.isLand(lon: lon, lat: lat) {
                    dots.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
                }
            }
        }
        return dots
    }

    private struct Arcs: Shape {
        /// Longitude and latitude of each route's two ends.
        var ends: [[CGPoint]]
        var world: CGRect

        func path(in rect: CGRect) -> Path {
            var path = Path()
            for e in ends {
                let runs = RouteMap.runs(CLLocationCoordinate2D(latitude: e[0].y, longitude: e[0].x),
                                         CLLocationCoordinate2D(latitude: e[1].y, longitude: e[1].x))
                path.addPath(Path(RouteMap.arc(runs, in: world)))
            }
            return path
        }
    }
}

// MARK: - The year's dial

/// The year as a clock of twelve months: a bar per month, as long as the time flown in it.
struct MonthDial: View {
    var minutes: [Int]
    @Environment(\.artProgress) private var progress

    var body: some View {
        ZStack {
            Bars(lengths: minutes.map { _ in 0 }, progress: 1)
                .stroke(YearInReviewCard.ink.opacity(0.3), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            Bars(lengths: Self.lengths(minutes), progress: progress)
                .stroke(YearInReviewCard.gold, style: StrokeStyle(lineWidth: 6, lineCap: .round))
            ForEach(Array(Self.initials.enumerated()), id: \.offset) { i, initial in
                let angle = Double(i) * .pi / 6
                Text(verbatim: initial)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(minutes.indices.contains(i) && minutes[i] > 0 ? YearInReviewCard.ink : YearInReviewCard.soft)
                    .offset(x: sin(angle) * 40, y: -cos(angle) * 40)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// Each month's share of the fullest one.
    static func lengths(_ minutes: [Int]) -> [Double] {
        let most = Double(max(minutes.max() ?? 0, 1))
        return minutes.map { Double($0) / most }
    }

    static var initials: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = FlightActivityDisplay.uiLocale
        return calendar.veryShortStandaloneMonthSymbols
    }

    private struct Bars: Shape {
        var lengths: [Double]
        var progress: Double
        var animatableData: Double { get { progress } set { progress = newValue } }

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let centre = CGPoint(x: rect.midX, y: rect.midY), inner: CGFloat = 58, outer = min(rect.width, rect.height) / 2 - 4
            for (i, length) in lengths.enumerated() where length > 0 || lengths.allSatisfy({ $0 == 0 }) {
                let angle = Double(i) * .pi / 6
                let far = inner + (outer - inner) * CGFloat(length * progress)
                func at(_ r: CGFloat) -> CGPoint { CGPoint(x: centre.x + sin(angle) * r, y: centre.y - cos(angle) * r) }
                path.move(to: at(inner))
                path.addLine(to: at(max(far, inner + 0.1)))
            }
            return path
        }
    }
}

// MARK: - Time lost

/// The minutes lost, swept on a twelve-hour clock; each further twelve hours is a ring inside.
struct LostDial: View {
    var minutes: Int
    @Environment(\.artProgress) private var progress
    static let rings = 5

    var body: some View {
        let laps = Self.laps(minutes)
        ZStack {
            Circle().inset(by: 10).stroke(YearInReviewCard.rule, lineWidth: 1)
            ForEach(0..<12) { i in
                Rectangle().fill(YearInReviewCard.soft)
                    .frame(width: i % 3 == 0 ? 1.4 : 0.8, height: i % 3 == 0 ? 10 : 6)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            ForEach(Array(laps.enumerated()), id: \.offset) { i, lap in
                Circle().inset(by: 24 + CGFloat(i) * 13)
                    .trim(from: 0, to: lap * progress)
                    .stroke(YearInReviewCard.gold, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// The sweep as shares of twelve hours, one per ring, the outer one first.
    static func laps(_ minutes: Int) -> [Double] {
        guard minutes > 0 else { return [] }
        let whole = min(minutes / 720, rings), rest = Double(minutes % 720) / 720
        let full = Array(repeating: 1.0, count: whole)
        return whole < rings && rest > 0 ? full + [max(rest, 0.004)] : full
    }
}

// MARK: - Stamps

/// A stamp per airport, as an entry officer would leave them: a ring, a box or an oval, a little askew, with
/// the code and the day. The first is the airport used most, in amber.
struct StampSheet: View {
    var stamps: [YearInReview.Stamp]
    var lookup: (String) -> Airport?
    @Environment(\.artProgress) private var progress

    /// Where each stamp goes in a 304 x 236 sheet, its turn and its outline.
    private static let places: [(x: CGFloat, y: CGFloat, turn: Double, kind: Int)] = [
        (62, 64, -9, 0), (190, 44, 5, 1), (246, 114, -8, 2), (142, 128, -5, 1), (58, 178, 9, 2), (212, 194, 6, 1),
    ]
    static var limit: Int { places.count }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(stamps.prefix(Self.limit).enumerated().reversed()), id: \.element.icao) { i, stamp in
                let place = Self.places[i]
                let shown = min(1, max(0, progress * 2 - Double(i) * 0.18))
                Stamp(code: PassportLists.code(stamp.icao, lookup: lookup), day: Self.day(stamp, lookup: lookup),
                      kind: place.kind, ink: i == 0 ? YearInReviewCard.gold : YearInReviewCard.ink.opacity(0.78))
                    .scaleEffect(1.18 - 0.18 * shown)
                    .opacity(shown)
                    .rotationEffect(.degrees(place.turn))
                    .position(x: place.x, y: place.y)
            }
        }
        .frame(width: 304, height: 236)
        .accessibilityHidden(true)
    }

    /// "10 MAR", in the airport's own time.
    static func day(_ stamp: YearInReview.Stamp, lookup: (String) -> Airport?) -> String {
        let style = Date.FormatStyle(locale: FlightActivityDisplay.uiLocale, timeZone: lookup(stamp.icao)?.timeZone ?? .gmt)
        return stamp.date.formatted(style.day().month(.abbreviated)).uppercased()
    }

    private struct Stamp: View {
        var code: String
        var day: String
        var kind: Int
        var ink: Color

        var body: some View {
            let size = kind == 0 ? CGSize(width: 108, height: 108) : kind == 1 ? CGSize(width: 108, height: 62)
                : CGSize(width: 104, height: 68)
            VStack(spacing: 1) {
                Text(verbatim: code).font(.system(size: 25, weight: .medium)).tracking(1)
                Text(verbatim: day).font(.system(size: 9.5, weight: .medium, design: .monospaced)).tracking(1)
            }
            .foregroundStyle(ink)
            .frame(width: size.width, height: size.height)
            .background { outline(inset: 0).fill(YearInReviewCard.paper) }
            .overlay { outline(inset: 0.8).stroke(ink, lineWidth: 1.6) }
            .overlay { outline(inset: 5).stroke(ink.opacity(0.55), lineWidth: 0.8) }
        }

        private func outline(inset: CGFloat) -> AnyShape {
            switch kind {
            case 0: AnyShape(Circle().inset(by: inset))
            case 1: AnyShape(RoundedRectangle(cornerRadius: max(2, 9 - inset), style: .continuous).inset(by: inset))
            default: AnyShape(Ellipse().inset(by: inset))
            }
        }
    }
}

// MARK: - The cover

/// The year's own lines: every route flown as an arc between its two airports, with no map behind. No two
/// years, and no two travellers, have the same.
enum RouteSignature {
    /// The routes with every line taking the short way round the world, so a Pacific crossing does not run
    /// across the whole drawing. Points are (longitude, latitude).
    static func unwrapped(_ routes: [(CGPoint, CGPoint)]) -> [(CGPoint, CGPoint)] {
        guard let home = routes.first?.0.x else { return [] }
        func near(_ lon: CGFloat, _ to: CGFloat) -> CGFloat {
            var d = (lon - to).truncatingRemainder(dividingBy: 360)
            if d > 180 { d -= 360 } else if d < -180 { d += 360 }
            return to + d
        }
        return routes.map { a, b in
            let from = CGPoint(x: near(a.x, home), y: a.y)
            return (from, CGPoint(x: near(b.x, from.x), y: b.y))
        }
    }

    /// The arcs scaled to fill `frame`.
    static func path(_ routes: [(CGPoint, CGPoint)], in frame: CGRect) -> Path { drawing(routes, in: frame).lines }

    static func drawing(_ routes: [(CGPoint, CGPoint)], in frame: CGRect) -> (lines: Path, stops: [CGPoint]) {
        var lines = Path(), stops: [CGPoint] = []
        for (a, b) in unwrapped(routes) {
            let from = CGPoint(x: a.x * RouteMap.parallel, y: -a.y), to = CGPoint(x: b.x * RouteMap.parallel, y: -b.y)
            guard from != to else { continue }
            let mid = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            // Always bowed towards the pole, as the great circle is.
            let dx = to.x - from.x, dy = to.y - from.y, side: CGFloat = dx >= 0 ? 1 : -1
            lines.move(to: from)
            lines.addQuadCurve(to: to, control: CGPoint(x: mid.x + dy * 0.42 * side, y: mid.y - dx * 0.42 * side))
            stops += [from, to]
        }
        let box = lines.boundingRect
        guard !lines.isEmpty, box.width > 0 || box.height > 0 else { return (Path(), []) }
        // A drawing, not a map: routes that run east to west are stretched upwards, so they fill the cover.
        let x = min(frame.width / max(box.width, 0.001), frame.height / max(box.height, 0.001))
        let y = min(frame.height / max(box.height, 0.001), x * 2.2)
        let fit = CGAffineTransform(translationX: frame.midX, y: frame.midY).scaledBy(x: x, y: y)
            .translatedBy(x: -box.midX, y: -box.midY)
        return (lines.applying(fit), stops.map { $0.applying(fit) })
    }
}
