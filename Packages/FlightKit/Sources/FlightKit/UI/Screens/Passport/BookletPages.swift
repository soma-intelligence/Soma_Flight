import CoreLocation
import SwiftUI

/// Who the passport belongs to: the name and the photo printed on it.
public struct Traveller: Sendable, Equatable {
    public var name: String?
    public var photo: Data?
    public var id: UUID?

    public init(name: String? = nil, photo: Data? = nil, id: UUID? = nil) { self.name = name; self.photo = photo; self.id = id }
}

public extension EnvironmentValues {
    /// Set by the shells from the profile; the previews leave it empty.
    @Entry var traveller = Traveller()
}

// MARK: - The opening spread

/// Inside the cover: the world with the year's routes, under a line of the airports flown. Turned a quarter
/// on the leaf, so it reads once the booklet lies on its side: 555 wide, 372 high.
struct BookletMapPage: View {
    var review: YearInReview
    var lookup: (String) -> Airport?

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.18, green: 0.10, blue: 0.40), Color(red: 0.13, green: 0.06, blue: 0.29), Color(red: 0.03, green: 0.01, blue: 0.07)],
                           startPoint: .top, endPoint: .bottom)
            SecurityPrint(figure: .waves)
            PassportTicker(codes: review.airports.compactMap { lookup($0)?.iata }).padding(.top, 17)
            RuledWorld(routes: review.routes, lookup: lookup).frame(width: 520).padding(.top, 54)
            FlagRow(codes: review.countries).padding(.top, 326)
        }
        .frame(width: Booklet.leaf.height, height: Booklet.leaf.width)
        .clipShape(LeafShape(spine: .bottom))
        .accessibilityHidden(true)
    }
}

/// The page with the bearer and the figures.
struct BookletDataPage: View {
    var review: YearInReview
    var unit: DistanceUnit
    @Environment(\.traveller) private var traveller

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.03, green: 0.01, blue: 0.07), Color(red: 0.10, green: 0.05, blue: 0.21), Color(red: 0.17, green: 0.10, blue: 0.36)],
                           startPoint: .top, endPoint: .bottom)
            SecurityPrint(figure: .lattice)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: YearInReviewFacts.heading(review.year)).font(Booklet.type(25)).foregroundStyle(Booklet.lavender)
                        HStack(spacing: 6) {
                            ChipMark(color: Booklet.faint, width: 18)
                            Text(verbatim: YearInReviewFacts.languages).font(Booklet.type(15, .medium)).foregroundStyle(Booklet.faint)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    Spacer(minLength: 12)
                    UserAvatar(photo: traveller.photo, name: traveller.name, id: traveller.id, size: 46)
                }
                HStack(alignment: .top, spacing: 0) {
                    stat("Flights", [(PassportFacts.count(review.flights), "")], size: 38).frame(width: 206, alignment: .leading)
                    stat("Flight distance", [distance], size: 38)
                }
                .padding(.top, 20)
                HStack(alignment: .top, spacing: 0) {
                    stat("Flight time", review.flightMinutes > 0 ? PassportFacts.hoursMinutes(UInt64(review.flightMinutes)) : [("--", "")], size: 27).frame(width: 206, alignment: .leading)
                    stat("Airports", [(PassportFacts.count(review.airports.count), "")], size: 27).frame(width: 206, alignment: .leading)
                    stat("Airlines", [(PassportFacts.count(review.airlines.count), "")], size: 27)
                }
                .padding(.top, 16)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(PassportFacts.mrz(name: traveller.name, year: review.year, flights: review.flights, issued: .now), id: \.self) {
                        Text(verbatim: $0)
                    }
                }
                .font(.system(size: 18, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .padding(EdgeInsets(top: 30, leading: 24, bottom: 26, trailing: 24))
        }
        .frame(width: Booklet.leaf.height, height: Booklet.leaf.width)
        .clipShape(LeafShape(spine: .top))
        .accessibilityElement(children: .combine)
    }

    private var distance: (number: String, unit: String) { TravelFacts.distanceParts(review.distanceKm, unit) }

    private func stat(_ label: String, _ parts: [(number: String, unit: String)], size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: UIText.localized(label).uppercased()).font(Booklet.type(17)).foregroundStyle(Booklet.lavender)
            BookletFigure(parts: parts, size: size)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// "11,541 km", "15h 34m": figures heavy, units light.
struct BookletFigure: View {
    var parts: [(number: String, unit: String)]
    var size: CGFloat

    var body: some View {
        parts.enumerated().reduce(Text(verbatim: "")) { text, item in
            let (i, p) = item
            let gap = p.unit.count > 1 ? "\u{2009}" : ""
            let number = Text(verbatim: (i > 0 ? "\u{2009}" : "") + p.number).font(Booklet.type(size, .bold))
            let unit = Text(verbatim: gap + UIText.localized(p.unit)).font(Booklet.type(size * 0.78, .regular))
            return Text("\(text)\(number)\(unit)")
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// The spread flat and open, for the last page and the shared images: 555 x 744.
struct BookletSpread: View {
    var review: YearInReview
    var unit: DistanceUnit
    var lookup: (String) -> Airport?

    var body: some View {
        VStack(spacing: 0) {
            BookletMapPage(review: review, lookup: lookup)
            BookletDataPage(review: review, unit: unit)
        }
    }
}

// MARK: - The pages

/// One page of the booklet, upright: a drawing and the figure it draws.
struct BookletPage: View {
    var page: YearInReview.Page
    var review: YearInReview
    var unit: DistanceUnit
    var lookup: (String) -> Airport?
    @Environment(\.reference) private var reference
    @Environment(\.bookletPhotos) private var photos

    static let width = Booklet.leaf.width - Booklet.margin - 25

    var body: some View {
        ZStack(alignment: .topLeading) {
            Booklet.paper
            SecurityPrint(figure: print)
            content
                .frame(width: Self.width, alignment: .leading)
                .padding(.leading, Booklet.margin)
            PunchedName()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 22)
        }
        .foregroundStyle(.white)
        .frame(width: Booklet.leaf.width, height: Booklet.leaf.height)
        .clipShape(LeafShape())
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: spoken))
    }

    private var print: SecurityPrint.Figure {
        switch page {
        case .world, .delays: .rings
        case .longest, .stamps: .waves
        case .airports, .moments: .lattice
        case .airlines, .aircraft: .grid
        case .home, .time: .contours
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .world: world
        case .time: time
        case .longest: longest
        case .stamps: stamps
        case .airports: airports
        case .airlines: airlines
        case .aircraft: aircraft
        case .delays: delays
        case .home: home
        case .moments: moments
        }
    }

    /// The words over a page's figure; they also name its picture in Share.
    static func heading(_ page: YearInReview.Page) -> String {
        switch page {
        case .world: UIText.localized("Around the world")
        case .time: UIText.localized("In the air")
        case .longest: UIText.localized("Your longest flight was")
        case .stamps: UIText.localized("Your stamps")
        case .airports: UIText.localized("You visited")
        case .airlines: UIText.localized("You flew with")
        case .aircraft: UIText.localized("You flew on")
        case .delays: UIText.localized("Lost to delays")
        case .home: UIText.localized("Your main airport")
        case .moments: UIText.localized("You were there")
        }
    }

    /// What a drawing says beyond the printed words, for VoiceOver.
    private var spoken: String {
        switch page {
        case .stamps:
            review.stamps.map { "\(AirportFacts.countryName($0.country)), \(YearInReviewFacts.stampDate($0.day))" }.joined(separator: ". ")
        case .airlines:
            review.airlines.map { "\(reference.airline($0.code)?.name ?? $0.code), \(YearInReviewFacts.times($0.flights))" }.joined(separator: ". ")
        case .aircraft:
            review.types.map { "\(reference.type($0.icao)?.name ?? $0.icao), \(YearInReviewFacts.times($0.flights))" }.joined(separator: ". ")
        case .moments: photos.map { lookup($0.icao)?.city ?? $0.icao }.joined(separator: ", ")
        case .world, .time, .longest, .airports, .delays, .home: ""
        }
    }

    // MARK: Around the world

    private var world: some View {
        let far = TravelFacts.distanceParts(review.distanceKm, unit)
        return VStack(alignment: .leading, spacing: 0) {
            heading.padding(.top, 24)
            BookletFigure(parts: [far], size: 52)
            change(YearInReviewFacts.distanceChange(review, unit))
            LapsGlobe(laps: review.earthLaps, centre: centre)
                .frame(width: Self.width, height: 272)
                .padding(.top, 14)
            typed(YearInReviewFacts.worldLine(review.earthLaps)).padding(.top, 14)
        }
    }

    /// The globe turns towards the airport used most, a little north of the equator.
    private var centre: CLLocationCoordinate2D {
        let here = review.home.flatMap { lookup($0.icao) }
        return CLLocationCoordinate2D(latitude: min(32, max(-20, (here?.lat ?? 20) * 0.6)), longitude: (here?.lon ?? 0) + 18)
    }

    // MARK: Days

    private var time: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading.padding(.top, 24)
            BookletFigure(parts: Self.daysHours(review.flightMinutes), size: 52)
            change(YearInReviewFacts.daysFlown(review.diary.days))
            DiaryDots(diary: review.diary).frame(width: Self.width, height: DiaryDots.height(review.diary, room: 300)).padding(.top, 20)
            if let line = YearInReviewFacts.busiestLine(review.diary, year: review.year) { typed(line).padding(.top, 16) }
        }
    }

    /// "3d 14h" from a day up, "18h 20m" below.
    static func daysHours(_ minutes: Int) -> [(number: String, unit: String)] {
        guard minutes >= 1_440 else { return PassportFacts.hoursMinutes(UInt64(max(0, minutes))) }
        return [("\(minutes / 1_440)", "d"), ("\(minutes % 1_440 / 60)", "h")]
    }

    // MARK: Longest against shortest

    @ViewBuilder private var longest: some View {
        if let long = review.longest, let short = review.shortest, let stretch = review.stretch {
            VStack(alignment: .leading, spacing: 0) {
                StretchSnake(ratio: stretch).frame(width: Self.width, height: 292).padding(.top, 16)
                heading
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(verbatim: Self.ratio(stretch)).font(Booklet.type(50, .bold))
                    Text("x your shortest").font(Booklet.type(33, .regular))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                table([long, short]).padding(.top, 12)
            }
        }
    }

    /// "7", "2.4": whole from ten up or when it is whole.
    static func ratio(_ r: Double) -> String {
        let tenth = (r * 10).rounded() / 10
        return r >= 10 || tenth == tenth.rounded() ? String(Int(r.rounded())) : PassportFacts.multiple(tenth)
    }

    private func table(_ legs: [YearInReview.Leg]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow { ForEach(["Flight", "In the air", "Distance"], id: \.self) { cell(UIText.localized($0).uppercased(), Booklet.faint) } }
            ForEach(Array(legs.enumerated()), id: \.offset) { i, leg in
                Rectangle().fill(Booklet.hairline).frame(height: 1).gridCellColumns(3)
                GridRow {
                    let ink = i == 0 ? Booklet.lavender : Booklet.faint
                    cell(PassportLists.code(leg.originIcao, lookup: lookup) + "-" + PassportLists.code(leg.destinationIcao, lookup: lookup), ink)
                    cell(leg.minutes.map(YearInReviewFacts.duration) ?? "--", ink)
                    cell(TravelFacts.distance(leg.distanceKm, unit), ink)
                }
            }
        }
    }

    private func cell(_ s: String, _ ink: Color) -> some View {
        Text(verbatim: s).font(Booklet.type(14.5)).foregroundStyle(ink)
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 10)
            .frame(width: Self.width / 3, height: 26, alignment: .leading)
            .overlay(alignment: .leading) { Rectangle().fill(Booklet.hairline).frame(width: 1) }
    }

    // MARK: Countries

    private var stamps: some View {
        VStack(alignment: .leading, spacing: 0) {
            StampSheet(stamps: review.stamps, lookup: lookup).frame(width: Self.width, height: 338).padding(.top, 22)
            heading.padding(.top, 18)
            count(review.stamps.count, YearInReviewFacts.countries(review.stamps.count))
            change(YearInReviewFacts.newCountries(review.newCountries))
        }
    }

    // MARK: Airports

    private var airports: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlatWorld(routes: review.routes, lookup: lookup)
                .frame(width: Booklet.leaf.width - 14, height: 206)
                .padding(.leading, -20)
                .padding(.top, 32)
            heading.padding(.top, 22)
            count(review.airports.count, YearInReviewFacts.airports(review.airports.count))
            change(YearInReviewFacts.countChange(review.airports.count, review.previous?.airports))
            HStack(spacing: 13) {
                ForEach(review.airports.prefix(7), id: \.self) { icao in
                    VStack(spacing: 3) {
                        CountryFlag(code: lookup(icao)?.country, size: 27, decorative: true)
                        Text(verbatim: PassportLists.code(icao, lookup: lookup)).font(Booklet.type(13.5)).foregroundStyle(Booklet.faint)
                    }
                }
                if review.airports.count > 7 {
                    Text(verbatim: "+\(review.airports.count - 7)").font(Booklet.type(17)).foregroundStyle(Booklet.lavender).padding(.bottom, 18)
                }
            }
            .padding(.top, 13)
            typed(YearInReviewFacts.airportsLine(review.airports.count)).padding(.top, 13)
        }
    }

    // MARK: Airlines

    private var airlines: some View {
        VStack(alignment: .leading, spacing: 0) {
            AirlineBlocks(airlines: review.airlines).frame(width: Self.width, height: 252).padding(.top, 35)
            heading.padding(.top, 24)
            count(review.airlines.count, YearInReviewFacts.airlines(review.airlines.count))
            change(YearInReviewFacts.countChange(review.airlines.count, review.previous?.airlines))
            typed(YearInReviewFacts.airlinesLine(review.airlines.count)).padding(.top, 16)
        }
    }

    // MARK: Aircraft

    private var aircraft: some View {
        VStack(alignment: .leading, spacing: 0) {
            FleetProfiles(types: review.types).frame(width: Self.width, height: 304).padding(.top, 26)
            heading.padding(.top, 24)
            count(review.types.count, YearInReviewFacts.types(review.types.count))
            if let tail = review.tail { typed(YearInReviewFacts.tailLine(tail)).padding(.top, 10) }
        }
    }

    // MARK: Delays

    @ViewBuilder private var delays: some View {
        if let p = review.punctuality {
            VStack(alignment: .leading, spacing: 0) {
                ArrivalBars(arrivals: p.arrivals).frame(width: Self.width, height: 282).padding(.top, 26)
                heading.padding(.top, 20)
                BookletFigure(parts: PassportFacts.hoursMinutes(UInt64(max(0, p.lostMinutes))), size: 50)
                change(YearInReviewFacts.onTime(p))
                typed(YearInReviewFacts.worstLine(p) { lookup($0)?.city ?? $0 }).padding(.top, 13)
            }
        }
    }

    // MARK: Photos

    private var moments: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading.padding(.top, 24)
            PhotoPrints(photos: photos, lookup: lookup).frame(width: Self.width, height: 424).padding(.top, 8)
        }
    }

    // MARK: Main airport

    @ViewBuilder private var home: some View {
        if let home = review.home {
            VStack(alignment: .leading, spacing: 0) {
                HomeCompass(home: home, unit: unit, lookup: lookup).frame(width: Self.width, height: 318).padding(.top, 14)
                heading.padding(.top, 6)
                Text(verbatim: PassportLists.code(home.icao, lookup: lookup)).font(Booklet.type(50, .bold))
                change(YearInReviewFacts.homeLine(home.flights))
                HStack(spacing: 12) {
                    ForEach(Array(home.spokes.prefix(3).enumerated()), id: \.element.icao) { i, spoke in
                        if i > 0 { Rectangle().fill(Booklet.hairline).frame(width: 1, height: 32) }
                        HStack(spacing: 8) {
                            CountryFlag(code: lookup(spoke.icao)?.country, size: 26, decorative: true)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: YearInReviewFacts.times(spoke.flights).uppercased()).font(Booklet.type(13)).foregroundStyle(Booklet.faint)
                                Text(verbatim: PassportLists.code(spoke.icao, lookup: lookup)).font(Booklet.type(15, .bold))
                            }
                        }
                    }
                }
                .lineLimit(1)
                .padding(.top, 11)
            }
        }
    }

    // MARK: Type

    private var heading: some View {
        Text(verbatim: Self.heading(page).uppercased()).font(Booklet.type(15)).foregroundStyle(Booklet.lavender)
            .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func count(_ n: Int, _ word: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(verbatim: PassportFacts.count(n)).font(Booklet.type(50, .bold))
            Text(verbatim: word).font(Booklet.type(34, .regular))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    @ViewBuilder private func change(_ s: String?) -> some View {
        if let s { Text(verbatim: s.uppercased()).font(Booklet.type(14.5)).foregroundStyle(Booklet.faint).lineLimit(1).minimumScaleFactor(0.7) }
    }

    private func typed(_ s: String) -> some View {
        Text(verbatim: s).font(Booklet.typed(14)).lineSpacing(3).lineLimit(3).minimumScaleFactor(0.8)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Drawings

/// The longest flight as one long line that winds down the page, and the shortest beside its start: both on
/// the same scale.
struct StretchSnake: View {
    var ratio: Double
    @Environment(\.artProgress) private var progress

    /// How much of the page's line each takes. The shortest fills a row when it can; past what the page holds,
    /// both shrink together.
    static func lengths(_ ratio: Double, row: CGFloat, page: CGFloat) -> (long: CGFloat, short: CGFloat) {
        let short = min(row, page / CGFloat(max(ratio, 1)))
        return (short * CGFloat(ratio), short)
    }

    var body: some View {
        GeometryReader { geo in
            let whole = Winding(rows: 7), rect = CGRect(origin: .zero, size: geo.size)
            let page = whole.length(in: rect), row = whole.row(in: rect)
            let l = Self.lengths(ratio, row: row, page: page)
            let long = l.long / page, end = whole.path(in: rect).trimmedPath(from: 0, to: max(0.001, long)).currentPoint ?? .zero
            ZStack(alignment: .topLeading) {
                Text("Shortest").textCase(.uppercase).font(Booklet.type(14)).foregroundStyle(Booklet.faint).offset(x: 16, y: 0)
                Capsule().fill(Booklet.lavender.opacity(0.5)).frame(width: max(16, l.short) * progress, height: 8).offset(x: 12, y: 21)
                whole.trim(from: 0, to: long * progress)
                    .stroke(Booklet.lavender, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                ForEach([CGPoint(x: 16, y: 40), end], id: \.x) { p in
                    Circle().fill(Booklet.lavender).stroke(Booklet.paperMid, lineWidth: 2.4).frame(width: 13, height: 13).position(p)
                        .opacity(p == end ? (progress > 0.98 ? 1 : 0) : 1)
                }
                Text("Longest").textCase(.uppercase).font(Booklet.type(14)).foregroundStyle(Booklet.lavender).offset(x: 16, y: 49)
            }
        }
        .accessibilityHidden(true)
    }

    struct Winding: Shape {
        var rows: Int
        static let gap: CGFloat = 38, top: CGFloat = 40, inset: CGFloat = 16

        func row(in rect: CGRect) -> CGFloat { rect.width - 2 * Self.inset - Self.gap / 2 }
        func length(in rect: CGRect) -> CGFloat {
            CGFloat(rows) * (rect.width - 2 * Self.inset - Self.gap / 2) + CGFloat(rows - 1) * .pi * Self.gap / 2
        }

        func path(in rect: CGRect) -> Path {
            var p = Path()
            let r = Self.gap / 2, left = Self.inset, right = rect.width - Self.inset - r
            p.move(to: CGPoint(x: left, y: Self.top))
            for i in 0..<rows {
                let y = Self.top + CGFloat(i) * Self.gap, east = i % 2 == 0
                p.addLine(to: CGPoint(x: east ? right : left + r, y: y))
                if i < rows - 1 {
                    p.addArc(center: CGPoint(x: east ? right : left + r, y: y + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: !east)
                }
            }
            return p
        }
    }
}

/// The flat world in a chart's frame, the airports as lit dots and the routes under them.
private struct FlatWorld: View {
    var routes: [YearInReview.Route]
    var lookup: (String) -> Airport?
    @Environment(\.artProgress) private var progress

    var body: some View {
        let ends = RuledWorld.ends(routes, lookup)
        GeometryReader { geo in
            let map = CGRect(x: 14, y: (geo.size.height - (geo.size.width - 28) * RouteMap.aspect) / 2,
                             width: geo.size.width - 28, height: (geo.size.width - 28) * RouteMap.aspect)
            ZStack {
                RoundedRectangle(cornerRadius: geo.size.height * 0.46, style: .circular).stroke(.white.opacity(0.2), lineWidth: 1.2)
                Canvas { ctx, size in
                    var rules = Path()
                    for y in [0, size.height] { rules.move(to: CGPoint(x: -20, y: y)); rules.addLine(to: CGPoint(x: size.width + 20, y: y)) }
                    ctx.stroke(rules, with: .color(.white.opacity(0.12)), lineWidth: 1)
                    ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height * 0.46))
                    let land = Path(RouteMap.land(in: map))
                    ctx.fill(land, with: .color(.white.opacity(0.11)), style: FillStyle(eoFill: true))
                    ctx.stroke(land, with: .color(.white.opacity(0.16)), lineWidth: 0.7)
                }
                Group {
                    RouteArcs(ends: ends).trim(from: 0, to: progress).stroke(Booklet.lavender.opacity(0.6), lineWidth: 1.1)
                    AirportDots(ends: ends, radius: 3.6).fill(.white).opacity(progress)
                        .shadow(color: Booklet.lavender, radius: 4)
                }
                .frame(width: map.width, height: map.height)
                .position(x: map.midX, y: map.midY)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The airlines as panes of one window, each as large as its share of the flights.
struct AirlineBlocks: View {
    var airlines: [YearInReview.AirlineCount]
    @Environment(\.artProgress) private var progress
    static let limit = 7

    struct Pane: Equatable { var code: String?; var flights: Int; var rect: CGRect }

    /// Cuts `rect` by the counts: the largest first, across the longer side each time. Past `limit` the rest
    /// share the last pane.
    static func panes(_ airlines: [YearInReview.AirlineCount], in rect: CGRect) -> [Pane] {
        var rows: [(String?, Int)] = airlines.prefix(limit).map { ($0.code, $0.flights) }
        let rest = airlines.dropFirst(limit).reduce(0) { $0 + $1.flights }
        if rest > 0 { rows.append((nil, rest)) }
        return cut(rows[...], rect)
    }

    private static func cut(_ rows: ArraySlice<(String?, Int)>, _ rect: CGRect) -> [Pane] {
        guard let first = rows.first else { return [] }
        if rows.count == 1 { return [Pane(code: first.0, flights: first.1, rect: rect)] }
        let total = rows.reduce(0) { $0 + $1.1 }
        // As many of the largest as make about half.
        var n = 0, sum = 0
        repeat { sum += rows[rows.startIndex + n].1; n += 1 } while sum * 2 < total && n < rows.count - 1
        let share = CGFloat(sum) / CGFloat(max(total, 1))
        let (a, b) = rect.width >= rect.height
            ? rect.divided(atDistance: rect.width * share, from: .minXEdge) : rect.divided(atDistance: rect.height * share, from: .minYEdge)
        return cut(rows.prefix(n), a) + cut(rows.dropFirst(n), b)
    }

    var body: some View {
        GeometryReader { geo in
            ForEach(Array(Self.panes(airlines, in: CGRect(origin: .zero, size: geo.size)).enumerated()), id: \.offset) { i, pane in
                let small = min(pane.rect.width, pane.rect.height) < 74
                ZStack(alignment: .topLeading) {
                    // Plain, not a fade: Quartz writes a fade to clear as white in the PDF.
                    Color.white.opacity(0.085)
                    if let code = pane.code { AirlineMark(airline: code, size: small ? 20 : 26, decorative: true).padding(small ? 6 : 9) }
                    Text(verbatim: (pane.code == nil ? "+" : "") + PassportFacts.count(pane.flights))
                        .font(Booklet.type(small ? 20 : max(28, min(54, pane.rect.width * 0.26)), .bold))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.leading, small ? 7 : 11)
                        .padding(.bottom, small ? 3 : 5)
                }
                .frame(width: pane.rect.width, height: pane.rect.height)
                .overlay { Rectangle().stroke(.white.opacity(0.2), lineWidth: 1) }
                .offset(x: pane.rect.minX, y: pane.rect.minY)
                .opacity(min(1, max(0, progress * 2 - Double(i) * 0.15)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The airport used most at the centre of a compass: a blade per destination, towards it, longer the farther
/// it is and wider the more it was flown.
struct HomeCompass: View {
    var home: YearInReview.Home
    var unit: DistanceUnit
    var lookup: (String) -> Airport?
    @Environment(\.artProgress) private var progress
    static let rings: [Double] = [500, 2_000, 5_000]
    static let limit = 8

    /// Share of the radius for a distance: the square root, so a short hop still shows next to an ocean.
    static func reach(_ km: Double) -> CGFloat { CGFloat(min(0.93, max(0.24, (km / 13_000).squareRoot()))) }

    /// Where each code goes, past the end of its blade. Two airports close together (London and Paris from San
    /// Francisco) would print over each other: the second moves along, and past two tries it stays unnamed.
    static func tags(_ home: YearInReview.Home, centre c: CGPoint, radius r: CGFloat) -> [String: CGPoint] {
        var placed: [String: CGPoint] = [:]
        for spoke in home.spokes.prefix(limit) {
            let a = spoke.bearing * .pi / 180
            for push in [0, 14, 28] as [CGFloat] {
                let d = r * reach(spoke.distanceKm) + 11 + 12 * abs(sin(a)) + push
                let at = CGPoint(x: c.x + sin(a) * d, y: c.y - cos(a) * d)
                if placed.values.allSatisfy({ abs($0.x - at.x) > 40 || abs($0.y - at.y) > 13 }) { placed[spoke.icao] = at; break }
            }
        }
        return placed
    }

    var body: some View {
        GeometryReader { geo in
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2), r = min(geo.size.width, geo.size.height) / 2 - 26
            let tags = Self.tags(home, centre: c, radius: r)
            ZStack {
                Canvas { ctx, _ in
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.34)), lineWidth: 1.2)
                    for ring in Self.rings {
                        let q = r * Self.reach(ring)
                        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - q, y: c.y - q, width: 2 * q, height: 2 * q)), with: .color(.white.opacity(0.2)), style: StrokeStyle(lineWidth: 0.9, dash: [2.5, 3]))
                    }
                    var ticks = Path()
                    for i in 0..<72 {
                        let a = Double(i) * .pi / 36, long: CGFloat = i % 6 == 0 ? 8 : 4
                        ticks.move(to: CGPoint(x: c.x + sin(a) * r, y: c.y - cos(a) * r))
                        ticks.addLine(to: CGPoint(x: c.x + sin(a) * (r + long), y: c.y - cos(a) * (r + long)))
                    }
                    ctx.stroke(ticks, with: .color(.white.opacity(0.34)), lineWidth: 1)
                }
                ForEach(Array(["N", "E", "S", "W"].enumerated()), id: \.offset) { i, letter in
                    let a = Double(i) * .pi / 2
                    Text(verbatim: letter).font(Booklet.type(14)).foregroundStyle(Booklet.faint)
                        .position(x: c.x + sin(a) * (r + 18), y: c.y - cos(a) * (r + 18))
                }
                ForEach(Self.rings, id: \.self) { ring in
                    Text(verbatim: TravelFacts.distance(Int(ring), unit).uppercased()).font(Booklet.type(9.5)).foregroundStyle(Booklet.faint)
                        .padding(.horizontal, 3).background(Booklet.paperMid.opacity(0.9))
                        .position(x: c.x, y: c.y + r * Self.reach(ring))
                }
                let most = Double(home.spokes.first?.flights ?? 1)
                ForEach(Array(home.spokes.prefix(Self.limit).enumerated()), id: \.element.icao) { i, spoke in
                    let a = spoke.bearing * .pi / 180, far = r * Self.reach(spoke.distanceKm)
                    Blade(length: far * progress, width: 7 + 11 * CGFloat(Double(spoke.flights) / most)).fill(Booklet.lavender.opacity(i < 3 ? 1 : 0.6))
                        .rotationEffect(.radians(a)).position(c)
                    if let at = tags[spoke.icao] {
                        Text(verbatim: PassportLists.code(spoke.icao, lookup: lookup) + " \(spoke.flights)").font(Booklet.type(13, .bold))
                            .fixedSize()
                            .position(at)
                            .opacity(progress)
                    }
                }
                Circle().fill(Color(red: 0.36, green: 0.27, blue: 0.52)).frame(width: 42, height: 42).position(c)
                Text(verbatim: PassportLists.code(home.icao, lookup: lookup)).font(Booklet.type(14, .bold)).position(c)
            }
        }
        .accessibilityHidden(true)
    }

    /// A blade pointing up from the middle of its frame.
    private struct Blade: Shape {
        var length: CGFloat
        var width: CGFloat
        var animatableData: CGFloat { get { length } set { length = newValue } }

        func path(in rect: CGRect) -> Path {
            guard length > 24 else { return Path() }
            var p = Path()
            let c = CGPoint(x: rect.midX, y: rect.midY)
            p.move(to: CGPoint(x: c.x - 1.6, y: c.y - 24)); p.addLine(to: CGPoint(x: c.x + 1.6, y: c.y - 24))
            p.addLine(to: CGPoint(x: c.x + width / 2, y: c.y - length)); p.addLine(to: CGPoint(x: c.x - width / 2, y: c.y - length))
            p.closeSubpath()
            return p
        }
    }
}
