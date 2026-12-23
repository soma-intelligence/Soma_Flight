import ImageIO
import SwiftUI

// The drawings of the passport's pages on countries, days, aircraft, delays and photos. Like the others
// (BookletPages.swift), each is drawn from the review, in points of a leaf, and grows with `artProgress`.

// MARK: - Countries

/// A stamp per country, in the order they were earned, pressed a little askew like an officer in a hurry.
struct StampSheet: View {
    var stamps: [YearInReview.Stamp]
    var lookup: (String) -> Airport?
    @Environment(\.artProgress) private var progress
    static let limit = 20

    /// Columns and rows for `n` stamps on a page taller than it is wide.
    static func grid(_ n: Int) -> (columns: Int, rows: Int) {
        switch n {
        case ...1: (1, 1)
        case 2: (1, 2)
        case 3, 4: (2, 2)
        case 5, 6: (2, 3)
        case 7...9: (3, 3)
        case 10...12: (3, 4)
        case 13...16: (4, 4)
        default: (4, 5)
        }
    }

    var body: some View {
        let more = stamps.count > Self.limit
        let shown = more ? Array(stamps.prefix(Self.limit - 1)) : stamps
        let grid = Self.grid(shown.count + (more ? 1 : 0))
        GeometryReader { geo in
            let w = geo.size.width / CGFloat(grid.columns), h = geo.size.height / CGFloat(grid.rows)
            let side = min(w * (grid.columns == 1 ? 0.62 : 1.02), h * 1.04, 168)
            ForEach(Array(shown.enumerated()), id: \.offset) { i, stamp in
                let seed = Self.seed(stamp.country)
                let last = i / grid.columns == (shown.count - 1) / grid.columns && !more
                // A short last row sits in the middle.
                let inRow = last ? (shown.count - 1) % grid.columns + 1 : grid.columns
                let x = (CGFloat(i % grid.columns) + 0.5) * w + CGFloat(grid.columns - inRow) * w / 2 + Self.jitter(seed, 0) * w * 0.07
                let y = (CGFloat(i / grid.columns) + 0.5) * h + Self.jitter(seed, 8) * h * 0.06
                let t = min(1, max(0, progress * (1 + 0.6 * Double(shown.count) / 6) - Double(i) * 0.1))
                CountryStamp(stamp: stamp, code: PassportLists.code(stamp.icao, lookup: lookup), seed: seed, look: i)
                    .scaleEffect(side / CountryStamp.side)
                    .frame(width: side, height: side)
                    .rotationEffect(.degrees(Double(Self.jitter(seed, 16)) * 15))
                    // It comes down on the page.
                    .scaleEffect(1 + 0.5 * (1 - t)).opacity(t)
                    .position(x: x, y: y)
            }
            if more {
                Text(verbatim: "+\(stamps.count - shown.count)").font(Booklet.type(30, .bold)).foregroundStyle(Booklet.lavender)
                    .position(x: (CGFloat(shown.count % grid.columns) + 0.5) * w, y: (CGFloat(shown.count / grid.columns) + 0.5) * h)
                    .opacity(progress)
            }
        }
        .accessibilityHidden(true)
    }

    /// The same country always gets the same stamp.
    static func seed(_ country: String) -> UInt32 {
        country.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }

    /// -1 to 1, from eight bits of the seed.
    private static func jitter(_ seed: UInt32, _ shift: UInt32) -> CGFloat { CGFloat((seed >> shift) & 0xFF) / 127.5 - 1 }
}

/// One stamp: a double border in one of four shapes, the country, the airport and the day, a jet that lands or
/// leaves, worn like a real one. Ours: no country's own stamp or arms is copied.
struct CountryStamp: View {
    var stamp: YearInReview.Stamp
    var code: String
    var seed: UInt32
    /// Its place in the passport: neighbours never share a shape or an ink.
    var look: Int
    static let side: CGFloat = 150
    static let inks = [Color(red: 0.80, green: 0.71, blue: 1), Color(red: 0.56, green: 0.90, blue: 0.84),
                       Color(red: 1, green: 0.70, blue: 0.82), Color(red: 1, green: 0.83, blue: 0.56)]

    private enum Form: CaseIterable { case square, round, cut, wide }
    private var form: Form { Form.allCases[(look + look / 4) % 4] }
    private var ink: Color { Self.inks[(look + look / 2) % 4] }

    var body: some View {
        let size = form == .wide ? CGSize(width: 148, height: 112) : form == .round ? CGSize(width: 138, height: 138) : CGSize(width: 134, height: 122)
        ZStack {
            outline(size).stroke(lineWidth: 3.2)
            outline(CGSize(width: size.width - 13, height: size.height - 13)).stroke(lineWidth: 1.1)
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    if stamp.isNew { Image(systemName: "star.fill").font(.system(size: 9, weight: .bold)) }
                    Text(verbatim: AirportFacts.countryName(stamp.country).uppercased()).font(Booklet.type(14, .bold))
                        .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                }
                .frame(width: size.width - (form == .round || form == .wide ? 52 : 30))
                HStack(spacing: 6) {
                    JetFromAbove().rotationEffect(.degrees(stamp.isArrival ? 135 : 45)).frame(width: 18, height: 18)
                    Text(verbatim: code).font(Booklet.type(33, .heavy))
                }
                Text(verbatim: YearInReviewFacts.stampDate(stamp.day)).font(Booklet.type(13.5, .bold))
            }
            .lineLimit(1)
        }
        .foregroundStyle(ink)
        .frame(width: Self.side, height: Self.side)
        .mask { Wear(seed: seed) }
    }

    private func outline(_ size: CGSize) -> some Shape {
        Outline(form: form == .round || form == .wide ? .ellipse : form == .square ? .rounded : .octagon, size: size)
    }

    private struct Outline: Shape {
        enum Form { case ellipse, rounded, octagon }
        var form: Form
        var size: CGSize

        func path(in rect: CGRect) -> Path {
            let r = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
            switch form {
            case .ellipse: return Path(ellipseIn: r)
            case .rounded: return Path(roundedRect: r, cornerRadius: 14, style: .continuous)
            case .octagon:
                let c = min(r.width, r.height) * 0.2
                var p = Path()
                p.addLines([CGPoint(x: r.minX + c, y: r.minY), CGPoint(x: r.maxX - c, y: r.minY), CGPoint(x: r.maxX, y: r.minY + c),
                            CGPoint(x: r.maxX, y: r.maxY - c), CGPoint(x: r.maxX - c, y: r.maxY), CGPoint(x: r.minX + c, y: r.maxY),
                            CGPoint(x: r.minX, y: r.maxY - c), CGPoint(x: r.minX, y: r.minY + c)])
                p.closeSubpath()
                return p
            }
        }
    }

    /// Where the ink took: whole, but for specks and one side pressed less.
    private struct Wear: View {
        var seed: UInt32

        var body: some View {
            Canvas { ctx, size in
                let a = Double(seed & 0xFF) / 255 * 2 * .pi
                let from = CGPoint(x: size.width * (0.5 + 0.5 * cos(a)), y: size.height * (0.5 + 0.5 * sin(a)))
                let to = CGPoint(x: size.width - from.x, y: size.height - from.y)
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [.black, .black.opacity(0.92), .black.opacity(0.55)]), startPoint: from, endPoint: to))
                ctx.blendMode = .destinationOut
                var random = UInt64(seed) &* 7_919 &+ 104_729
                func next() -> CGFloat {
                    random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    return CGFloat(random >> 40) / CGFloat(1 << 24)
                }
                for _ in 0..<150 {
                    let r = 0.3 + next() * 1.1
                    ctx.fill(Path(ellipseIn: CGRect(x: next() * size.width, y: next() * size.height, width: 2 * r, height: 2 * r)), with: .color(.black.opacity(0.8)))
                }
            }
        }
    }
}

// MARK: - Days

/// The year as a page of dots, a row per month and a dot per day, the days flown lit; the whole history as a
/// row per year and a square per month, brighter the more it holds.
struct DiaryDots: View {
    var diary: YearInReview.Diary
    @Environment(\.artProgress) private var progress

    /// A year fills the room; a short history takes only what its rows need.
    static func height(_ diary: YearInReview.Diary, room: CGFloat) -> CGFloat {
        isByDay(diary) ? room : min(room, 18 + 42 * CGFloat(diary.rows.count))
    }

    private static func isByDay(_ diary: YearInReview.Diary) -> Bool { diary.rows.count == 12 && diary.rows.contains { $0.flights.count > 12 } }

    var body: some View {
        let byDay = Self.isByDay(diary)
        let columns = byDay ? 31 : 12
        let most = max(1, diary.rows.flatMap(\.flights).max() ?? 1)
        Canvas { ctx, size in
            let left: CGFloat = byDay ? 22 : 38, top: CGFloat = byDay ? 0 : 18
            let w = (size.width - left) / CGFloat(columns), h = min(42, (size.height - top) / CGFloat(max(1, diary.rows.count)))
            // A label per row while they fit, else one in two, in five.
            let skip = h >= 11 ? 1 : h >= 6 ? 2 : 5
            for (i, row) in diary.rows.enumerated() {
                let y = top + (CGFloat(i) + 0.5) * h
                if i % skip == 0 {
                    let label = byDay ? YearInReviewFacts.monthInitial(row.label) : String(row.label)
                    ctx.draw(Text(verbatim: label).font(Booklet.type(min(14, h * 0.8 * CGFloat(skip)))).foregroundStyle(Booklet.faint), at: CGPoint(x: 0, y: y), anchor: .leading)
                }
                for (j, n) in row.flights.enumerated() {
                    let at = CGPoint(x: left + (CGFloat(j) + 0.5) * w, y: y)
                    // The dots light in the order of the year.
                    let t = min(1, max(0, progress * 1.5 - 0.5 * (Double(i) + Double(j) / Double(columns)) / Double(diary.rows.count)))
                    if byDay {
                        if n == 0 { dot(ctx, at, 1.5, .white.opacity(0.26)); continue }
                        dot(ctx, at, 9.5 * t, Booklet.lavender.opacity(0.2))
                        dot(ctx, at, 1.5 + 3.4 * t, Booklet.lavender)
                        // A second flight the same day puts a ring round it.
                        if n > 1 { ctx.stroke(Path(ellipseIn: CGRect(x: at.x - 7.2, y: at.y - 7.2, width: 14.4, height: 14.4)), with: .color(Booklet.lavender.opacity(t)), lineWidth: 1.2) }
                    } else {
                        let cell = CGRect(x: at.x - w / 2 + 1.5, y: at.y - h / 2 + 1.5, width: w - 3, height: max(1, h - 3))
                        let shape = Path(roundedRect: cell, cornerRadius: min(5, cell.height / 3), style: .continuous)
                        ctx.fill(shape, with: .color(.white.opacity(0.07)))
                        if n > 0 { ctx.fill(shape, with: .color(Booklet.lavender.opacity(t * (0.32 + 0.68 * Double(n) / Double(most))))) }
                    }
                }
            }
            if !byDay {
                for j in 0..<12 {
                    ctx.draw(Text(verbatim: YearInReviewFacts.monthInitial(j + 1)).font(Booklet.type(12)).foregroundStyle(Booklet.faint),
                             at: CGPoint(x: left + (CGFloat(j) + 0.5) * w, y: 6))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func dot(_ ctx: GraphicsContext, _ at: CGPoint, _ r: CGFloat, _ ink: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r)), with: .color(ink))
    }
}

// MARK: - Aircraft

/// The types flown in profile, all on one scale: an A380 dwarfs an ATR here as it does on the apron. From our
/// own geometry, in lines, with no airline's paint.
struct FleetProfiles: View {
    var types: [YearInReview.TypeCount]
    @Environment(\.artProgress) private var progress
    @Environment(\.reference) private var reference
    static let limit = 5

    /// Points per metre, so the longest fills the width and all the rows fit the height.
    static func scale(_ sizes: [CGSize], in box: CGSize, gap: CGFloat) -> CGFloat {
        guard let long = sizes.map(\.width).max(), long > 0 else { return 0 }
        let tall = sizes.reduce(0) { $0 + $1.height }
        return min(box.width / long, (box.height - gap * CGFloat(sizes.count - 1)) / max(tall, 1))
    }

    var body: some View {
        let shown = types.prefix(Self.limit).map { row in
            let type = reference.type(row.icao)
            let g = AircraftGeometry.geometry(type: type), floor = AircraftGeometry.floor(type: type, gearDown: false)
            return (row: row, name: type?.name ?? row.icao, geometry: g, size: CGSize(width: g.lengthM, height: g.heightM - floor))
        }
        GeometryReader { geo in
            let gap: CGFloat = 10, s = Self.scale(shown.map(\.size), in: geo.size, gap: gap)
            VStack(alignment: .leading, spacing: gap) {
                ForEach(Array(shown.enumerated()), id: \.offset) { i, one in
                    let t = min(1, max(0, progress * 1.6 - Double(i) * 0.15))
                    ZStack(alignment: .topLeading) {
                        profile(one.geometry, s).frame(width: one.size.width * s, height: one.size.height * s)
                            // Rolls in, nose first.
                            .offset(x: 46 * (1 - t)).opacity(t)
                        HStack(spacing: 6) {
                            Text(verbatim: one.name).font(Booklet.type(13.5)).foregroundStyle(Booklet.lavender)
                            Text(verbatim: PassportFacts.count(one.row.flights)).font(Booklet.type(13.5, .bold)).foregroundStyle(.white)
                        }
                        .fixedSize()
                        // Over the nose, where only the sky is.
                        .offset(y: max(-6, (one.geometry.heightM - one.geometry.fuselageTopM) * s - 19))
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            if types.count > Self.limit {
                Text(verbatim: "+\(types.count - Self.limit)").font(Booklet.type(17)).foregroundStyle(Booklet.lavender)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .accessibilityHidden(true)
    }

    private func profile(_ g: AircraftGeometry, _ s: CGFloat) -> some View {
        Canvas { ctx, _ in
            let toView = CGAffineTransform(a: s, b: 0, c: 0, d: -s, tx: 0, ty: g.heightM * s)
            for layer in AircraftLayer.allCases where layer != .gear && layer != .gearFar && layer != .doors {
                for shape in g.shapes where shape.layer == layer {
                    let path = shape.path.applying(toView)
                    switch shape.part {
                    case .hull, .fairing, .fin, .tailplane, .wing, .flapFairing, .winglet, .pylon, .nacelle:
                        ctx.fill(path, with: .color(Color(red: 0.24, green: 0.15, blue: 0.45)))
                        ctx.stroke(path, with: .color(Booklet.lavender.opacity(layer == .wingFar || layer == .engineFar ? 0.4 : 0.85)), lineWidth: 0.9)
                    case .window, .cockpit: ctx.fill(path, with: .color(Booklet.lavender.opacity(0.75)))
                    case .propeller, .spinner, .inlet: ctx.stroke(path, with: .color(Booklet.lavender.opacity(0.6)), lineWidth: 0.6)
                    default: break
                    }
                }
            }
        }
    }
}

// MARK: - Delays

/// Every arrival against the timetable, in the order they were flown: a bar up for late, down for early, on one
/// scale. From 15 minutes late a bar turns rose, as the industry counts.
struct ArrivalBars: View {
    /// Minutes, early below zero.
    var arrivals: [Int]
    @Environment(\.artProgress) private var progress
    static let late = Color(red: 1, green: 0.55, blue: 0.66)

    /// The scale's two ends, in minutes: at least half an hour late and ten minutes early.
    static func reach(_ arrivals: [Int]) -> (late: Double, early: Double) {
        (Double(max(30, arrivals.max() ?? 0)), Double(max(10, -(arrivals.min() ?? 0))))
    }

    var body: some View {
        Canvas { ctx, size in
            let reach = Self.reach(arrivals), top: CGFloat = 20, bottom: CGFloat = 20
            let perMinute = (size.height - top - bottom) / (reach.late + reach.early)
            let zero = top + reach.late * perMinute
            let step = size.width / CGFloat(max(arrivals.count, 6)), w = max(0.8, min(13, step * 0.62))
            let left = (size.width - step * CGFloat(arrivals.count)) / 2
            for (minutes, words) in [(60.0, "1h"), (30, "30m"), (120, "2h"), (180, "3h")] where minutes <= reach.late && minutes >= reach.late / 5 {
                let y = zero - minutes * perMinute
                var rule = Path()
                rule.move(to: CGPoint(x: 26, y: y)); rule.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(rule, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 0.8, dash: [2.5, 3]))
                ctx.draw(Text(verbatim: words).font(Booklet.type(11.5)).foregroundStyle(Booklet.faint), at: CGPoint(x: 0, y: y), anchor: .leading)
            }
            for (i, m) in arrivals.enumerated() {
                let t = min(1, max(0, progress * 1.6 - 0.6 * Double(i) / Double(arrivals.count)))
                let long = max(2.4, abs(Double(m)) * perMinute) * t
                let x = left + (CGFloat(i) + 0.5) * step - w / 2
                let bar = CGRect(x: x, y: m > 0 ? zero - long : zero, width: w, height: long)
                ctx.fill(Path(roundedRect: bar, cornerRadius: min(3, w / 2)), with: .color(m >= 15 ? Self.late : Booklet.lavender))
            }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: zero)); line.addLine(to: CGPoint(x: size.width, y: zero))
            ctx.stroke(line, with: .color(.white.opacity(0.55)), lineWidth: 1)
            ctx.draw(Text("Late").font(Booklet.type(12.5)).foregroundStyle(Booklet.faint), at: CGPoint(x: 0, y: 7), anchor: .leading)
            ctx.draw(Text("Early").font(Booklet.type(12.5)).foregroundStyle(Booklet.faint), at: CGPoint(x: 0, y: size.height - 7), anchor: .leading)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Photos

/// A journal photo ready to print in the passport.
struct BookletPhoto: Identifiable, Equatable, @unchecked Sendable {
    var id: JournalPhoto.ID
    /// Never drawn into again once decoded, so it crosses actors freely.
    var image: CGImage
    var icao: String
    var day: DateComponents

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    /// Decodes the journal's copies at print size, off the main actor. A photo that cannot be read is left out.
    static func load(_ prints: [JournalPrint]) async -> [BookletPhoto] {
        var out: [BookletPhoto] = []
        for one in prints {
            guard let image = await decode(one.image) else { continue }
            let f = one.flight, airport = PassportStore.bundledAirports(f.originIcao)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = f.originTz.flatMap(TimeZone.init(identifier:)) ?? airport?.timeZone ?? .gmt
            out.append(BookletPhoto(id: one.photo, image: image, icao: f.destinationIcao, day: calendar.dateComponents([.year, .month, .day], from: f.date)))
        }
        return out
    }

    @concurrent private static func decode(_ data: Data) async -> CGImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1_000]
        return CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
    }
}

extension EnvironmentValues {
    /// The photos of the passport's period; the shared images read them too.
    @Entry var bookletPhotos: [BookletPhoto] = []
}

/// One to four prints laid on the page, each with its city and its day.
struct PhotoPrints: View {
    var photos: [BookletPhoto]
    var lookup: (String) -> Airport?
    @Environment(\.artProgress) private var progress
    static let limit = 4

    struct Place: Equatable { var x: CGFloat; var y: CGFloat; var width: CGFloat; var turn: Double }

    /// Where `n` prints lie, as shares of the page.
    static func places(_ n: Int) -> [Place] {
        switch n {
        case ...1: [Place(x: 0.5, y: 0.47, width: 0.86, turn: -2.5)]
        case 2: [Place(x: 0.40, y: 0.27, width: 0.68, turn: -4), Place(x: 0.61, y: 0.72, width: 0.68, turn: 3.5)]
        case 3: [Place(x: 0.33, y: 0.24, width: 0.60, turn: -5), Place(x: 0.69, y: 0.47, width: 0.58, turn: 4.5), Place(x: 0.35, y: 0.75, width: 0.60, turn: -2)]
        default: [Place(x: 0.27, y: 0.25, width: 0.53, turn: -4.5), Place(x: 0.75, y: 0.30, width: 0.51, turn: 3.5),
                  Place(x: 0.25, y: 0.74, width: 0.51, turn: 3), Place(x: 0.74, y: 0.78, width: 0.53, turn: -4)]
        }
    }

    var body: some View {
        let shown = Array(photos.prefix(Self.limit)), places = Self.places(shown.count)
        GeometryReader { geo in
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, photo in
                let at = places[i], w = at.width * geo.size.width
                let t = min(1, max(0, progress * 1.6 - Double(i) * 0.18))
                Print(photo: photo, city: lookup(photo.icao)?.city ?? photo.icao, width: w)
                    .rotationEffect(.degrees(at.turn))
                    .offset(y: -26 * (1 - t)).opacity(t)
                    .position(x: at.x * geo.size.width, y: at.y * geo.size.height)
            }
        }
        .accessibilityHidden(true)
    }

    private struct Print: View {
        var photo: BookletPhoto
        var city: String
        var width: CGFloat

        var body: some View {
            let edge = width * 0.045
            VStack(alignment: .leading, spacing: edge * 0.8) {
                Image(decorative: photo.image, scale: 1).resizable().scaledToFill()
                    .frame(width: width - 2 * edge, height: (width - 2 * edge) * 0.94)
                    .clipped()
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: city).font(Booklet.typed(max(9.5, width * 0.056)))
                    Text(verbatim: YearInReviewFacts.stampDate(photo.day)).font(Booklet.typed(max(7.5, width * 0.042))).opacity(0.6)
                }
                .foregroundStyle(Color(red: 0.16, green: 0.10, blue: 0.30))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .padding([.top, .horizontal], edge)
            .padding(.bottom, edge * 0.8)
            .frame(width: width, alignment: .leading)
            .background(Color(red: 0.97, green: 0.96, blue: 0.94))
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 7, y: 4)
        }
    }
}
