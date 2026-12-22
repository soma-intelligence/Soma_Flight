import SwiftUI

/// Where the booklet is for a given position. Positions count turns: 0 the closed cover, 1 the opening spread,
/// 2 and on the pages, the last one the closing spread. Pure, so the tests read it.
enum BookletMotion {
    /// The booklet's place on the stage, in points of a 402 pt wide screen.
    struct Pose: Equatable {
        /// Degrees clockwise. The spreads lie on their side: the spine is level, the cover's back on top.
        var turn: Double
        var scale: Double
        /// The spine's offset from the middle of the stage.
        var x: Double
        var y: Double
    }

    static func poses(last: Int) -> [Pose] {
        (0...max(1, last)).map { i in
            switch i {
            case 0: Pose(turn: 0, scale: 0.917, x: -170, y: -6)
            case last where last > 1: Pose(turn: 90, scale: 0.5, x: 0, y: 20)
            case 1: Pose(turn: 90, scale: 0.678, x: 0, y: 2)
            default: Pose(turn: 0, scale: 1, x: -191, y: 0)
            }
        }
    }

    static func pose(_ position: Double, last: Int) -> Pose {
        let poses = poses(last: last), at = min(Double(last), max(0, position))
        let i = min(last - 1, Int(at)), t = at - Double(i)
        let a = poses[i], b = poses[i + 1]
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return Pose(turn: mix(a.turn, b.turn), scale: mix(a.scale, b.scale), x: mix(a.x, b.x), y: mix(a.y, b.y))
    }

    /// Where a drag puts the booklet: one to one with the finger, one turn per drag, and it resists past an end.
    static func position(from page: Int, translation: CGFloat, width: CGFloat, last: Int) -> Double {
        guard width > 0 else { return Double(page) }
        let at = Double(page) + min(1, max(-1, Double(-translation / width)))
        if at < 0 { return -give(-at) }
        if at > Double(last) { return Double(last) + give(at - Double(last)) }
        return at
    }

    /// The turn it settles on when the finger lifts, from where the drag was going.
    static func target(from page: Int, predicted: CGFloat, width: CGFloat, last: Int) -> Int {
        let step = predicted < -width * 0.4 ? 1 : predicted > width * 0.4 ? -1 : 0
        return min(last, max(0, page + step))
    }

    private static func give(_ pull: Double) -> Double { 0.1 * (1 - exp(-2 * pull)) }
}

/// One leaf on the spine: its front flat at 0, over at 1 with its back showing. It dims as it leaves the light.
private struct TurningLeaf<Front: View, Back: View>: View, Animatable {
    var turn: Double
    var front: Front
    var back: Back
    nonisolated var animatableData: Double { get { turn } set { turn = newValue } }

    var body: some View {
        let t = min(1, max(0, turn))
        ZStack {
            // Both stay in place: a page is not built again half way over.
            front.opacity(t <= 0.5 ? 1 : 0)
            back.scaleEffect(x: -1).opacity(t > 0.5 ? 1 : 0)
        }
        .brightness(-0.22 * sin(.pi * t))
        .rotation3DEffect(.degrees(-180 * t), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.42)
    }
}

/// A year as a passport, full screen: the cover, a spread with the map and the figures, a page each for the
/// distance, the longest flight, the airports, the airlines and the main airport, and the spread again to
/// share. A swipe, a tap or the arrow keys turn it; the booklet swings onto its side for the spreads. The
/// torch shows the ink printed for ultraviolet light. Everything is made on the device.
struct YearPassportView: View {
    var store: PassportStore
    var year: Int
    var lookup: (String) -> Airport?
    var onClose: () -> Void

    @State private var review: YearInReview?
    @State private var page = 0
    @State private var position = 0.0
    /// The leaf in the air, or the last one that was: drawn over the others.
    @State private var lifted = 0
    @State private var drawn: Set<Int> = [0]
    @State private var landed = 0
    @State private var landings = 0
    @State private var sideways: Bool?
    @State private var arrived = false
    @State private var torch = false
    @State private var beam: CGPoint?
    @State private var sharing = false
    @FocusState private var focused: Bool
    @Environment(\.units) private var units
    @Environment(\.traveller) private var traveller
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let settle = Animation.spring(duration: 0.62, bounce: 0.08)

    private var pages: [YearInReview.Page] { review?.pages ?? [] }
    /// The closing spread.
    private var last: Int { review == nil ? 0 : pages.count + 2 }

    var body: some View {
        GeometryReader { geo in
            let k = min(geo.size.width / 402, geo.size.height / 840)
            ZStack {
                PassportStage(dim: torch)
                closing(k)
                booklet(k)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.532)
                if torch { ultraviolet(geo.size, k) }
                foot(geo)
            }
            .contentShape(Rectangle())
            .gesture(turning(width: 372 * k))
            .onTapGesture(coordinateSpace: .local) { tapped($0, in: geo.size) }
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { bar }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.impact(weight: .light), trigger: landings)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.rightArrow, .space]) { _ in step(1) ? .handled : .ignored }
        .onKeyPress(.leftArrow) { step(-1) ? .handled : .ignored }
        .task(id: year) { await open() }
        .modifier(SharePresentation(shown: $sharing) {
            if let review { PassportShareView(review: review, unit: units.distance, lookup: lookup) { sharing = false } }
        })
    }

    // MARK: The booklet

    private func booklet(_ k: CGFloat) -> some View {
        let pose = last > 0 ? BookletMotion.pose(position, last: last) : BookletMotion.poses(last: 1)[0]
        let w = Booklet.leaf.width, h = Booklet.leaf.height
        return ZStack {
            // The back cover shows past the pages, and carries the booklet's shadow.
            BookletCover.shape.fill(Color(red: 0.12, green: 0.05, blue: 0.24))
                .frame(width: w, height: h - 4)
                .shadow(color: .black.opacity(0.34), radius: 26, y: 14)
                // The pages lie flat over it once the booklet is open at one.
                .offset(x: w / 2 + 11 * min(1, max(0.1, max(2 - position, position - Double(last - 1)))))
                .zIndex(-1)
            ForEach(max(0, page - 2)...min(max(0, last), page + 2), id: \.self) { i in
                leaf(i)
                    .frame(width: w, height: h)
                    .offset(x: w / 2)
                    .zIndex(i == lifted ? 1_000 : Double(i) < position ? Double(i) : Double(500 - i))
                    .accessibilityHidden(i != page && !(i == page - 1 && isSpread(page)))
            }
        }
        .frame(width: 2 * w, height: h)
        .rotationEffect(.degrees(reduceMotion ? BookletMotion.poses(last: max(1, last))[min(page, max(1, last))].turn : pose.turn))
        .scaleEffect(k * pose.scale * (arrived || reduceMotion ? 1 : 0.86))
        .rotationEffect(.degrees(arrived || reduceMotion ? 0 : 5))
        .offset(x: k * (pose.x - min(0, position) * 120), y: k * pose.y)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : nil, value: page)
    }

    private func isSpread(_ i: Int) -> Bool { i == 1 || (last > 1 && i == last) }

    @ViewBuilder private func leaf(_ i: Int) -> some View {
        TurningLeaf(turn: i == last && last > 0 ? 0 : position - Double(i), front: front(i), back: back(i))
            .overlay {
                // The shadow of the leaf lifting above.
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                    .clipShape(LeafShape())
                    .opacity(i > 0 ? min(1, max(0, 1 - (position - Double(i - 1)))) : 0)
                    .allowsHitTesting(false)
            }
            .environment(\.artProgress, drawn.contains(i) || drawn.contains(i + 1) && isSpread(i + 1) ? 1 : 0)
            .accessibilityIdentifier("yearPassport.page.\(i)")
            .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
    }

    @ViewBuilder private func front(_ i: Int) -> some View {
        if i == 0 {
            CoverWithSheen(year: year, moves: page == 0 && !reduceMotion)
        } else if let review {
            if i == 1 || i == last {
                BookletDataPage(review: review, unit: units.distance).rotationEffect(.degrees(-90))
                    .frame(width: Booklet.leaf.width, height: Booklet.leaf.height)
            } else if pages.indices.contains(i - 2) {
                BookletPage(page: pages[i - 2], review: review, unit: units.distance, lookup: lookup)
            }
        }
    }

    @ViewBuilder private func back(_ i: Int) -> some View {
        if let review, i == 0 || i == last - 1 {
            BookletMapPage(review: review, lookup: lookup).rotationEffect(.degrees(-90))
                .frame(width: Booklet.leaf.width, height: Booklet.leaf.height)
        } else {
            Booklet.paper.clipShape(LeafShape().scale(x: -1))
        }
    }

    // MARK: Turning

    private func turning(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: torch ? 0 : 10)
            .onChanged { drag in
                if torch { beam = drag.location; return }
                guard last > 0 else { return }
                if sideways == nil {
                    sideways = abs(drag.translation.width) > abs(drag.translation.height)
                    if sideways == true { lifted = drag.translation.width < 0 ? min(page, last - 1) : max(0, page - 1) }
                }
                guard sideways == true else { return }
                let at = BookletMotion.position(from: page, translation: drag.translation.width, width: width, last: last)
                withAnimation(.interactiveSpring(response: 0.12, dampingFraction: 1)) { position = at }
            }
            .onEnded { drag in
                defer { sideways = nil }
                if torch { return }
                if page == last, last > 0, drag.predictedEndTranslation.width < -width * 0.4 || drag.predictedEndTranslation.height < -160 {
                    settle(on: last); sharing = true
                    return
                }
                guard sideways == true, last > 0 else { return }
                settle(on: BookletMotion.target(from: page, predicted: drag.predictedEndTranslation.width, width: width, last: last))
            }
    }

    private func tapped(_ at: CGPoint, in size: CGSize) {
        if at.x < size.width * 0.28 { step(-1) } else if page == last, last > 0 { sharing = true } else { step(1) }
    }

    @discardableResult private func step(_ by: Int) -> Bool {
        guard last > 0, (0...last).contains(page + by) else { return false }
        lifted = by > 0 ? page : page - 1
        settle(on: page + by)
        return true
    }

    private func settle(on target: Int) {
        let turned = target != page
        page = target
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Self.settle, completionCriteria: .logicallyComplete) {
            position = Double(target)
        } completion: {
            guard page == target else { return }
            if turned { landings += 1 }
            withAnimation(.smooth(duration: 0.3)) { landed = target }
        }
        guard !drawn.contains(target) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9).delay(0.3)) { _ = drawn.insert(target) }
    }

    private func open() async {
        page = 0; position = 0; drawn = [0]; landed = 0; lifted = 0
        withAnimation(.spring(duration: 0.7, bounce: 0.18)) { arrived = true }
        let flights = store.allFlights, year = year
        let made = await Task.detached(priority: .userInitiated) { YearInReview.make(flights, year: year, now: .now) }.value
        guard !Task.isCancelled else { return }
        review = made
        focused = true
    }

    // MARK: Around the booklet

    private var bar: some View {
        VStack(spacing: 14) {
            HStack {
                StageButton(symbol: "xmark", label: "Close", action: onClose)
                Spacer(minLength: 8)
                Text(verbatim: YearInReviewFacts.title(year)).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                StageButton(symbol: torch ? "flashlight.on.fill" : "flashlight.off.fill", label: "Ultraviolet Light", on: torch) {
                    withAnimation(.smooth(duration: 0.35)) { torch.toggle() }
                }
                .accessibilityAddTraits(torch ? .isSelected : [])
            }
            HStack(spacing: 7) {
                ForEach(1..<max(2, last + 1), id: \.self) { i in
                    Capsule().fill(.white.opacity(0.16)).frame(height: 3.5)
                        .overlay(alignment: .leading) {
                            GeometryReader { g in
                                Capsule().fill(Booklet.lavender).frame(width: g.size.width * min(1, max(0, position - Double(i - 1))))
                            }
                        }
                }
            }
            .opacity(page == last && last > 0 ? 0 : 1)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .frame(maxWidth: 560)
    }

    /// The closing words over the closing spread.
    private func closing(_ k: CGFloat) -> some View {
        VStack(spacing: 6 * k) {
            Text("That was your \(String(year))").font(.system(size: 26 * k, weight: .bold)).foregroundStyle(.white)
            Text("Every mile of it is yours to keep, or to show.").font(.system(size: 16 * k)).foregroundStyle(.white.opacity(0.7))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 34)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 142 * k)
        .opacity(last > 0 ? max(0, 1 - 2 * (Double(last) - position)) : 0)
        .accessibilityHidden(page != last)
    }

    private func foot(_ geo: GeometryProxy) -> some View {
        VStack {
            Spacer()
            if page == last, last > 0 {
                Button { sharing = true } label: { ShimmerText("Share your passport").frame(minWidth: 200, minHeight: 44) }.buttonStyle(.plain)
                    .accessibilityIdentifier("yearPassport.share")
                    .opacity(landed == last ? 1 : 0)
            }
            ZStack {
                ShimmerText("Swipe left to open").opacity(arrived ? max(0, 1 - 1.6 * position) : 0).accessibilityHidden(page != 0)
                HStack(spacing: 11) {
                    UserAvatar(photo: traveller.photo, name: traveller.name, id: traveller.id, size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: YearInReviewFacts.owner(traveller.name, year: year)).font(.system(size: 15.5, weight: .medium)).foregroundStyle(.white)
                        Text("Made with Soma Flight").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.6))
                    }
                    .lineLimit(1)
                }
                .opacity(landed == page && page > 0 && sideways != true ? 1 : 0)
                .animation(.smooth(duration: 0.25), value: sideways)
                .animation(.smooth(duration: 0.25), value: page)
            }
            .frame(height: 44)
            .padding(.bottom, max(26, geo.safeAreaInsets.bottom + 8))
        }
        .padding(.horizontal, 24)
    }

    // MARK: Ultraviolet

    /// The booklet's hidden ink, lit where the torch points: rings, stars and jets in three fluorescent inks.
    private func ultraviolet(_ size: CGSize, _ k: CGFloat) -> some View {
        let at = beam ?? CGPoint(x: size.width * 0.5, y: size.height * 0.45)
        return ZStack {
            Color.black.opacity(0.42)
            RadialGradient(colors: [Color(red: 0.42, green: 0.30, blue: 1).opacity(0.62), Color(red: 0.36, green: 0.22, blue: 1).opacity(0.28), .clear],
                           center: .center, startRadius: 0, endRadius: 200 * k)
                .frame(width: 400 * k, height: 400 * k).position(at)
            FluorescentInk(seed: page)
                .shadow(color: Color(red: 0.5, green: 1, blue: 0.85).opacity(0.7), radius: 5)
                .mask { Circle().fill(RadialGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.62), .init(color: .clear, location: 1)], center: .center, startRadius: 0, endRadius: 176 * k)).frame(width: 352 * k, height: 352 * k).position(at) }
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
        .accessibilityHidden(true)
    }
}

// MARK: - The stage

/// The violet room the booklet lies in: a light from the left, dark corners.
struct PassportStage: View {
    var dim = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.16, green: 0.12, blue: 0.40)
                RadialGradient(stops: [.init(color: Color(red: 0.53, green: 0.37, blue: 0.89), location: 0), .init(color: Color(red: 0.42, green: 0.28, blue: 0.75), location: 0.45),
                                       .init(color: Color(red: 0.15, green: 0.11, blue: 0.38), location: 1)],
                               center: UnitPoint(x: 0.24, y: 0.52), startRadius: 0, endRadius: max(geo.size.width, geo.size.height) * 0.66)
                if dim { Color(red: 0.03, green: 0.02, blue: 0.10).opacity(0.72) }
            }
        }
    }
}

/// A round button of the stage.
struct StageButton: View {
    var symbol: String
    var label: LocalizedStringKey
    var on = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(on ? Color(red: 0.16, green: 0.10, blue: 0.36) : .white)
                .frame(width: 42, height: 42)
                .background(Circle().fill(on ? AnyShapeStyle(Booklet.lavender) : AnyShapeStyle(Color(red: 0.31, green: 0.22, blue: 0.62))))
                .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .minTapTarget(shape: Circle())
        .accessibilityLabel(Text(label))
    }
}

/// Words with a light passing over them; still with Reduce Motion.
struct ShimmerText: View {
    var key: LocalizedStringKey
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ key: LocalizedStringKey) { self.key = key }

    var body: some View {
        let words = Text(key).font(.system(size: 17, weight: .medium))
        words.foregroundStyle(.white.opacity(reduceMotion ? 1 : 0.62))
            .overlay {
                if !reduceMotion {
                    TimelineView(.animation) { context in
                        let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.6) / 2.6
                        words.foregroundStyle(.white).mask {
                            GeometryReader { g in
                                LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: g.size.width * 0.7).offset(x: g.size.width * (t * 2.2 - 0.9))
                            }
                        }
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// The cover with the light crossing its foil every few seconds while it is the page on show.
private struct CoverWithSheen: View {
    var year: Int
    var moves: Bool

    var body: some View {
        BookletCover(year: year)
            .overlay {
                if moves {
                    TimelineView(.animation) { context in
                        CoverSheen(year: year, at: min(1, context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.2) / 1.9))
                    }
                }
            }
    }
}

/// What the torch shows: rings, stars and jets, different on every page.
private struct FluorescentInk: View {
    var seed: Int
    private static let inks = [Color(red: 0.35, green: 1, blue: 0.75), Color(red: 1, green: 0.42, blue: 0.86), Color(red: 1, green: 0.93, blue: 0.35)]

    var body: some View {
        Canvas { ctx, size in
            var random = UInt64(seed &* 7_919 &+ 104_729)
            func next() -> CGFloat {
                random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return CGFloat(random >> 40) / CGFloat(1 << 24)
            }
            for figure in [SecurityPrint.Figure.rings, .contours] {
                ctx.stroke(SecurityPrint.path(figure, in: size), with: .color(Self.inks[(seed + (figure == .rings ? 0 : 1)) % 3].opacity(0.8)), lineWidth: 1.3)
            }
            for i in 0..<58 {
                let at = CGPoint(x: next() * size.width, y: next() * size.height), side = 18 + next() * 34
                let jet = JetFromAbove().path(in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
                    .applying(CGAffineTransform(rotationAngle: next() * 2 * .pi)).applying(CGAffineTransform(translationX: at.x, y: at.y))
                ctx.fill(jet, with: .color(Self.inks[i % 3]))
            }
        }
    }
}

/// The share screen: over the whole passport on iPhone, a sheet on the Mac.
private struct SharePresentation<Screen: View>: ViewModifier {
    @Binding var shown: Bool
    @ViewBuilder var screen: () -> Screen

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(isPresented: $shown, content: screen)
        #else
        content.sheet(isPresented: $shown) { screen().frame(width: 460, height: 760) }
        #endif
    }
}

#if DEBUG
/// The passport over the seed history.
struct YearPassportPreview: View {
    var year = 2025
    @State private var store: PassportStore?

    var body: some View {
        Group {
            if let store { YearPassportView(store: store, year: year, lookup: PreviewData.airport) {} } else { ProgressView() }
        }
        .task { store = await PassportPreview.makeStore(.full) }
    }
}

#Preview("Year passport") { YearPassportPreview() }
#endif
