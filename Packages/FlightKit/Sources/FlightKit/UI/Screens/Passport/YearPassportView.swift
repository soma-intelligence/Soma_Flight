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

    /// How far leaf `i` is over: 0 flat on the right, 1 flat on the left. The last leaf never turns.
    static func turn(of i: Int, at position: Double, last: Int) -> Double {
        i == last && last > 0 ? 0 : min(1, max(0, position - Double(i)))
    }

    /// Draw order: the leaf in the air on top, then those still to come, the nearest first, then those over.
    static func depth(of i: Int, at position: Double, lifted: Int) -> Double {
        i == lifted ? 1_000 : Double(i) < position ? Double(i) : Double(500 - i)
    }

    /// The shade the leaf above throws on leaf `i` until it is gone, 0 to 1.
    static func shade(on i: Int, at position: Double) -> Double { i > 0 ? min(1, max(0, 1 - (position - Double(i - 1)))) : 0 }

    /// How far the back cover sticks out past the pages: they lie flat over it once the booklet is open at one.
    static func coverEdge(at position: Double, last: Int) -> Double {
        11 * min(1, max(0.1, max(2 - position, position - Double(last - 1))))
    }

    static func isSpread(_ i: Int, last: Int) -> Bool { i == 1 || (last > 1 && i == last) }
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

/// What a booklet holds: the review, its pages in their order and the words on its cover.
struct BookletContent: Sendable {
    var review: YearInReview?
    /// "2026", "2019 - 2026".
    var mark: String
    var photos: [BookletPhoto] = []

    var pages: [YearInReview.Page] { review?.pages(photos: !photos.isEmpty) ?? [] }
    /// The closing spread: the cover, the opening spread, the pages, then this one.
    var last: Int { review == nil ? 0 : pages.count + 2 }
}

/// The booklet lying at `position`: its back cover, the leaves over, the one in the air, the ones to come.
struct BookletStack: View {
    var content: BookletContent
    var position: Double
    /// The leaf on show, or the one it goes to: only its neighbours are built.
    var page: Int
    var lifted: Int
    var drawn: Set<Int>?
    var unit: DistanceUnit
    var lookup: (String) -> Airport?
    var k: CGFloat
    var sheen = false
    /// Overrides the turn of the whole booklet (Reduce Motion goes from pose to pose with no swing).
    var turn: Double? = nil
    /// 0 while the booklet comes in, 1 once it lies there.
    var arrival: Double = 1
    /// Turns one leaf either way, for VoiceOver's swipe up and down.
    var onStep: ((Int) -> Void)? = nil

    private var last: Int { content.last }

    var body: some View {
        let pose = last > 0 ? BookletMotion.pose(position, last: last) : BookletMotion.poses(last: 1)[0]
        let w = Booklet.leaf.width, h = Booklet.leaf.height
        ZStack {
            // The back cover shows past the pages, and carries the booklet's shadow.
            BookletCover.shape.fill(Color(red: 0.12, green: 0.05, blue: 0.24))
                .frame(width: w, height: h - 4)
                .shadow(color: .black.opacity(0.34), radius: 26, y: 14)
                .offset(x: w / 2 + BookletMotion.coverEdge(at: position, last: last))
                .zIndex(-1)
            ForEach(max(0, page - 2)...min(max(0, last), page + 2), id: \.self) { i in
                leaf(i)
                    .frame(width: w, height: h)
                    .offset(x: w / 2)
                    .zIndex(BookletMotion.depth(of: i, at: position, lifted: lifted))
                    .accessibilityHidden(i != page && !(i == page - 1 && BookletMotion.isSpread(page, last: last)))
            }
        }
        .frame(width: 2 * w, height: h)
        .rotationEffect(.degrees(turn ?? pose.turn))
        .scaleEffect(k * pose.scale * (0.86 + 0.14 * arrival))
        .rotationEffect(.degrees(5 * (1 - arrival)))
        .offset(x: k * (pose.x - min(0, position) * 120), y: k * pose.y)
        .environment(\.bookletPhotos, content.photos)
        // Print: it grows with the booklet, not with the text size.
        .dynamicTypeSize(.large)
    }

    private func leaf(_ i: Int) -> some View {
        TurningLeaf(turn: i == last && last > 0 ? 0 : position - Double(i),
                    front: LeafFront(index: i, content: content, unit: unit, lookup: lookup, sheen: sheen && page == 0),
                    back: LeafBack(index: i, content: content, lookup: lookup))
            .overlay {
                // The shadow of the leaf lifting above.
                LeafShade().opacity(BookletMotion.shade(on: i, at: position)).allowsHitTesting(false)
            }
            .environment(\.artProgress, drawn.map { $0.contains(i) || $0.contains(i + 1) && BookletMotion.isSpread(i + 1, last: last) } ?? true ? 1 : 0)
            .accessibilityIdentifier("yearPassport.page.\(i)")
            .accessibilityAdjustableAction { onStep?($0 == .increment ? 1 : -1) }
    }
}

struct LeafShade: View {
    var body: some View {
        LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing).clipShape(LeafShape())
    }
}

/// The front of leaf `index`: the cover, the figures (lying on their side), a page.
struct LeafFront: View {
    var index: Int
    var content: BookletContent
    var unit: DistanceUnit
    var lookup: (String) -> Airport?
    var sheen = false

    var body: some View {
        if index == 0 {
            CoverWithSheen(mark: content.mark, moves: sheen)
        } else if let review = content.review {
            if BookletMotion.isSpread(index, last: content.last) {
                BookletDataPage(review: review, unit: unit).rotationEffect(.degrees(-90))
                    .frame(width: Booklet.leaf.width, height: Booklet.leaf.height)
            } else if content.pages.indices.contains(index - 2) {
                BookletPage(page: content.pages[index - 2], review: review, unit: unit, lookup: lookup)
            }
        }
    }
}

/// The back of leaf `index`: the map before a spread, plain paper elsewhere.
struct LeafBack: View {
    var index: Int
    var content: BookletContent
    var lookup: (String) -> Airport?

    var body: some View {
        if let review = content.review, index == 0 || index == content.last - 1 {
            BookletMapPage(review: review, lookup: lookup).rotationEffect(.degrees(-90))
                .frame(width: Booklet.leaf.width, height: Booklet.leaf.height)
        } else {
            Booklet.paper.clipShape(LeafShape().scale(x: -1))
        }
    }
}

/// A year as a passport, full screen, or the whole history: the cover, a spread with the map and the figures,
/// a page each for the distance, the days, the longest flight, the countries, the airports, the airlines, the
/// aircraft, the delays, the main airport and the traveller's photos, and the spread again to share. A swipe, a
/// tap or the arrow keys turn it; the booklet swings onto its side for the spreads. The title changes the year.
/// The torch shows the ink printed for ultraviolet light. Everything is made on the device.
struct YearPassportView: View {
    var store: PassportStore
    var lookup: (String) -> Airport?
    var onClose: () -> Void

    /// nil: the whole history.
    @State private var year: Int?
    @State private var content: BookletContent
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
    @State private var sharing: PassportShareItem?
    @FocusState private var focused: Bool
    @Environment(\.units) private var units
    @Environment(\.traveller) private var traveller
    @Environment(\.reference) private var reference
    @Environment(\.brandAssets) private var brandAssets
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let settle = Animation.spring(duration: 0.62, bounce: 0.08)

    init(store: PassportStore, year: Int?, lookup: @escaping (String) -> Airport?, onClose: @escaping () -> Void) {
        self.store = store; self.lookup = lookup; self.onClose = onClose
        _year = State(initialValue: year)
        _content = State(initialValue: BookletContent(mark: YearInReviewFacts.mark(year, years: store.years)))
    }

    /// The closing spread.
    private var last: Int { content.last }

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
        .modifier(SharePresentation(item: $sharing) { item in
            if let review = content.review {
                PassportShareView(review: review, content: content, unit: units.distance, lookup: lookup, item: item) { sharing = nil }
            }
        })
    }

    // MARK: The booklet

    private func booklet(_ k: CGFloat) -> some View {
        BookletStack(content: content, position: position, page: page, lifted: lifted, drawn: drawn, unit: units.distance, lookup: lookup, k: k,
                     sheen: page == 0 && !reduceMotion,
                     turn: reduceMotion ? BookletMotion.poses(last: max(1, last))[min(page, max(1, last))].turn : nil,
                     arrival: arrived || reduceMotion ? 1 : 0, onStep: { step($0) })
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : nil, value: page)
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
                    settle(on: last); sharing = .spread
                    return
                }
                guard sideways == true, last > 0 else { return }
                settle(on: BookletMotion.target(from: page, predicted: drag.predictedEndTranslation.width, width: width, last: last))
            }
    }

    private func tapped(_ at: CGPoint, in size: CGSize) {
        // A tap that just misses a button of the bar turns nothing.
        guard at.y > size.height * 0.17 else { return }
        if at.x < size.width * 0.28 { step(-1) } else if page == last, last > 0 { sharing = .spread } else { step(1) }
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

    /// Works the year out off the main actor; another year closes the booklet first, then changes its cover.
    private func open() async {
        withAnimation(.spring(duration: 0.7, bounce: 0.18)) { arrived = true }
        let flights = store.allFlights, year = year
        if page > 0 {
            lifted = 0
            settle(on: 0)
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.2 : 0.5))
        }
        async let made = Task.detached(priority: .userInitiated) { YearInReview.make(flights, year: year, now: .now) }.value
        async let photos = BookletPhoto.load(store.prints(year: year, limit: PhotoPrints.limit))
        let next = await BookletContent(review: made, mark: YearInReviewFacts.mark(year, years: store.years), photos: photos)
        guard !Task.isCancelled else { return }
        page = 0; position = 0; drawn = [0]; landed = 0; lifted = 0
        withAnimation(.smooth(duration: 0.25)) { content = next }
        focused = true
        await FleetProfiles.preload(next.review?.types ?? [], reference: reference, service: brandAssets)
    }

    // MARK: Around the booklet

    private var bar: some View {
        VStack(spacing: 14) {
            ZStack {
                title
                HStack(spacing: 8) {
                    StageButton(symbol: "xmark", label: "Close", action: onClose)
                    Spacer(minLength: 0)
                    StageButton(symbol: torch ? "flashlight.on.fill" : "flashlight.off.fill", label: "Ultraviolet Light", on: torch) {
                        withAnimation(.smooth(duration: 0.35)) { torch.toggle() }
                    }
                    .accessibilityAddTraits(torch ? .isSelected : [])
                    // The page on show, to send on its own.
                    StageButton(symbol: "square.and.arrow.up", label: "Share") { sharing = shown }
                        .disabled(last == 0)
                }
            }
            HStack(spacing: last > 9 ? 4 : 7) {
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

    /// The title; with more than one year it is a menu of them.
    @ViewBuilder private var title: some View {
        let years = YearInReview.years(store.allFlights)
        let words = Text(verbatim: YearInReviewFacts.title(year)).font(.system(size: 17, weight: .semibold))
        Group {
            if years.count > 1 {
                Menu {
                    Picker("Year", selection: $year) {
                        Text("All-Time").tag(Int?.none)
                        ForEach(years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    HStack(spacing: 5) {
                        words
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).opacity(0.7)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: YearInReviewFacts.title(year)))
            } else {
                words.accessibilityAddTraits(.isHeader)
            }
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.leading, 50)
        .padding(.trailing, 100)
        .frame(height: 44)
        .accessibilityIdentifier("yearPassport.title")
    }

    /// What Share offers first: the page on show, or the spread.
    private var shown: PassportShareItem {
        content.pages.indices.contains(page - 2) ? .page(content.pages[page - 2]) : .spread
    }

    /// The closing words over the closing spread.
    private func closing(_ k: CGFloat) -> some View {
        VStack(spacing: 6 * k) {
            Text(verbatim: YearInReviewFacts.closing(year, now: .now)).font(.system(size: 26 * k, weight: .bold)).foregroundStyle(.white)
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
                Button { sharing = .spread } label: { ShimmerText("Share your passport").frame(minWidth: 200, minHeight: 44) }.buttonStyle(.plain)
                    .accessibilityIdentifier("yearPassport.share")
                    .opacity(landed == last ? 1 : 0)
            }
            ZStack {
                ShimmerText("Swipe left to open").opacity(arrived ? max(0, 1 - 1.6 * position) : 0).accessibilityHidden(page != 0)
                PassportOwner(year: year)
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

/// "Ada Lovelace's 2026 Passport", with the photo: under the pages and at the foot of the film.
struct PassportOwner: View {
    var year: Int?
    var ink: Color = .white
    @Environment(\.traveller) private var traveller

    var body: some View {
        HStack(spacing: 11) {
            UserAvatar(photo: traveller.photo, name: traveller.name, id: traveller.id, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: YearInReviewFacts.owner(traveller.name, year: year)).font(.system(size: 15.5, weight: .medium))
                Text("Made with Soma Flight").font(.system(size: 12.5)).opacity(0.6)
            }
            .foregroundStyle(ink)
            .lineLimit(1)
        }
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
                    .accessibilityHidden(true)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// The cover with the light crossing its foil every few seconds while it is the page on show.
private struct CoverWithSheen: View {
    var mark: String
    var moves: Bool

    var body: some View {
        BookletCover(mark: mark)
            .overlay {
                if moves {
                    TimelineView(.animation) { context in
                        CoverSheen(mark: mark, at: min(1, context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.2) / 1.9))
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
    @Binding var item: PassportShareItem?
    @ViewBuilder var screen: (PassportShareItem) -> Screen

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(item: $item, content: screen)
        #else
        content.sheet(item: $item) { screen($0).frame(width: 460, height: 760) }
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
