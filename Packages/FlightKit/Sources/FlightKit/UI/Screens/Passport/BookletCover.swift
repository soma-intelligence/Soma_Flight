import SwiftUI

/// The cover: night blue cloth with a map pressed into it, and the title, a globe and the year (or the years
/// it spans) in gold foil.
/// The globe is ours: a grid, a rising route, and our own jet seen from above.
struct BookletCover: View {
    /// "2026", "2019 - 2026".
    var mark: String

    static let cloth = Color(red: 0x15 / 255, green: 0x1A / 255, blue: 0x3C / 255)
    static let gold = Color(red: 0xC9 / 255, green: 0xA0 / 255, blue: 0x5C / 255)
    static let light = Color(red: 0xFC / 255, green: 0xEB / 255, blue: 0xC4 / 255)

    var body: some View {
        ZStack {
            Self.cloth
            Canvas { ctx, size in
                // Cloth: two sets of threads.
                var weft = Path(), warp = Path()
                for y in stride(from: 0, to: size.height, by: 2.4) { weft.move(to: CGPoint(x: 0, y: y)); weft.addLine(to: CGPoint(x: size.width, y: y)) }
                for x in stride(from: 0, to: size.width, by: 2.4) { warp.move(to: CGPoint(x: x, y: 0)); warp.addLine(to: CGPoint(x: x, y: size.height)) }
                ctx.stroke(weft, with: .color(.white.opacity(0.028)), lineWidth: 0.8)
                ctx.stroke(warp, with: .color(.black.opacity(0.16)), lineWidth: 0.7)
                // The Atlantic pressed into it, larger than the cover.
                let map = CGRect(x: -size.width * 1.05, y: size.height * 0.34, width: size.width * 3.1, height: size.width * 3.1 * RouteMap.aspect)
                let land = Path(RouteMap.land(in: map))
                ctx.stroke(land, with: .color(.black.opacity(0.34)), lineWidth: 1.6)
                ctx.stroke(land.offsetBy(dx: 0, dy: 1.2), with: .color(.white.opacity(0.045)), lineWidth: 0.8)
            }
            foil
                .foregroundStyle(LinearGradient(colors: [Self.gold, Color(red: 0.88, green: 0.74, blue: 0.48), Self.gold],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
            // The fold beside the spine.
            HStack(spacing: 0) {
                Rectangle().fill(.black.opacity(0.4)).frame(width: 1.2)
                Rectangle().fill(.white.opacity(0.08)).frame(width: 0.8)
                Spacer(minLength: 0)
            }
            .padding(.leading, 6)
        }
        .frame(width: Booklet.leaf.width, height: Booklet.leaf.height)
        .clipShape(Self.shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(YearInReviewFacts.brand) Passport \(mark)"))
    }

    /// Boards do not swell like paper: square at the spine, round at the edge.
    static let shape = UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 27,
                                              topTrailingRadius: 27, style: .continuous)

    private var foil: some View { CoverFoil(mark: mark) }
}

/// The light passing over the foil, `at` 0 to 1: drawn over the cover, so only the foil is drawn again.
struct CoverSheen: View {
    var mark: String
    var at: Double

    var body: some View {
        CoverFoil(mark: mark).foregroundStyle(BookletCover.light)
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0.34), .init(color: .black, location: 0.5),
                                       .init(color: .clear, location: 0.66)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .scaleEffect(2.2)
                    .offset(x: Booklet.leaf.width * (at * 3.4 - 1.7))
            }
            .accessibilityHidden(true)
    }
}

/// Everything in gold on the cover.
private struct CoverFoil: View {
    var mark: String

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: YearInReviewFacts.brand).font(.system(size: 16, weight: .semibold)).tracking(2.4).padding(.top, 50)
            Text(verbatim: "PASSPORT").font(.system(size: 51, weight: .bold, design: .serif)).tracking(1.5).padding(.top, 1)
            FoilGlobe().frame(width: 236, height: 236).padding(.top, 46)
            Spacer(minLength: 0)
            Text(verbatim: mark).font(.system(size: 21, weight: .semibold)).tracking(1.5)
            ChipMark(color: BookletCover.gold, width: 30).padding(.top, 8).padding(.bottom, 32)
        }
        .frame(width: Booklet.leaf.width, height: Booklet.leaf.height)
    }
}

/// The emblem: a globe's grid, a route that rises across it to a star, our jet on the way.
private struct FoilGlobe: View {
    var body: some View {
        ZStack {
            Grid().stroke(style: StrokeStyle(lineWidth: 1.5)).padding(16)
                // The jet flies in front: the grid thins out behind it.
                .mask { RadialGradient(colors: [.black.opacity(0.16), .black], center: .center, startRadius: 34, endRadius: 82) }
            Circle().stroke(lineWidth: 2.2).padding(16)
            Circle().stroke(style: StrokeStyle(lineWidth: 1.6, dash: [1, 7.05], dashPhase: 0)).padding(5)
            Climb().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .mask { RadialGradient(colors: [.clear, .clear, .black], center: .center, startRadius: 0, endRadius: 62) }
            JetFromAbove().rotationEffect(.degrees(48)).frame(width: 92, height: 92)
            Image(systemName: "star.fill").font(.system(size: 13)).position(x: 218, y: 32)
        }
    }

    private struct Grid: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            let r = rect.width / 2, c = CGPoint(x: rect.midX, y: rect.midY)
            for k in [0.34, 0.72] as [CGFloat] { p.addEllipse(in: CGRect(x: c.x - r * k, y: c.y - r, width: 2 * r * k, height: 2 * r)) }
            p.move(to: CGPoint(x: c.x, y: c.y - r)); p.addLine(to: CGPoint(x: c.x, y: c.y + r))
            for y in [-0.62, -0.24, 0.24, 0.62] as [CGFloat] {
                let half = r * sqrt(1 - y * y), sag = -y * r * 0.28
                p.move(to: CGPoint(x: c.x - half, y: c.y + y * r))
                p.addQuadCurve(to: CGPoint(x: c.x + half, y: c.y + y * r), control: CGPoint(x: c.x, y: c.y + y * r - sag * 2))
            }
            return p
        }
    }

    private struct Climb: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.width * 0.05, y: rect.height * 0.86))
            p.addQuadCurve(to: CGPoint(x: rect.width * 0.9, y: rect.height * 0.16), control: CGPoint(x: rect.width * 0.5, y: rect.height * 0.66))
            return p
        }
    }
}

/// A small jet with its engines on the tail, seen from above, nose up.
struct JetFromAbove: Shape {
    func path(in rect: CGRect) -> Path {
        let half: [(CGFloat, CGFloat)] = [
            (0.500, 0.000), (0.528, 0.030), (0.548, 0.085), (0.556, 0.160), (0.556, 0.400), (0.965, 0.640), (0.985, 0.620),
            (0.992, 0.690), (0.960, 0.712), (0.556, 0.618), (0.556, 0.690), (0.592, 0.690), (0.606, 0.712), (0.606, 0.800),
            (0.592, 0.822), (0.552, 0.822), (0.534, 0.880), (0.700, 0.960), (0.700, 0.995), (0.520, 0.968), (0.500, 1.000),
        ]
        var p = Path()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        p.move(to: at(half[0].0, half[0].1))
        for q in half.dropFirst() { p.addLine(to: at(q.0, q.1)) }
        for q in half.reversed().dropFirst() { p.addLine(to: at(1 - q.0, q.1)) }
        p.closeSubpath()
        return p
    }
}

/// Two boarding passes and the passport over them, as the banner shows them.
struct PassportStack: View {
    var year: Int
    var height: CGFloat

    var body: some View {
        let k = height / Booklet.leaf.height
        ZStack {
            BoardingStub().rotationEffect(.degrees(-15)).offset(x: -150, y: 26)
            BoardingStub().rotationEffect(.degrees(-8)).offset(x: -96, y: 14)
            BookletCover(mark: String(year)).shadow(color: .black.opacity(0.35), radius: 16, x: -4, y: 6).rotationEffect(.degrees(4))
        }
        .frame(width: Booklet.leaf.width * 1.5, height: Booklet.leaf.height)
        .scaleEffect(k)
        .frame(width: Booklet.leaf.width * 1.5 * k, height: height)
        .accessibilityHidden(true)
    }

    private struct BoardingStub: View {
        var body: some View {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(red: 0.96, green: 0.96, blue: 0.95))
                VStack(alignment: .leading, spacing: 16) {
                    JetFromAbove().fill(.black.opacity(0.85)).frame(width: 34, height: 34)
                    ForEach(0..<3) { i in Capsule().fill(.black.opacity(0.22)).frame(width: [120, 84, 104][i], height: 11) }
                    Canvas { ctx, size in
                        // Bars, not a code: nothing here scans.
                        var x: CGFloat = 0
                        for i in 0..<34 { let w = CGFloat([2, 5, 3, 7, 2, 4][i % 6]); ctx.fill(Path(CGRect(x: x, y: 0, width: w, height: size.height)), with: .color(.black.opacity(0.8))); x += w + CGFloat([3, 2, 5][i % 3]) }
                    }
                    .frame(width: 150, height: 74)
                    .clipped()
                    ForEach(0..<4) { i in Capsule().fill(.black.opacity(0.16)).frame(width: [140, 96, 128, 70][i], height: 9) }
                }
                .padding(26)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 216, height: 500)
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        }
    }
}
