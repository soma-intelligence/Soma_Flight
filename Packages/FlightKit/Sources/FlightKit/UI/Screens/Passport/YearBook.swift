import SwiftUI

/// How a drag turns the booklet's pages. Positions count pages: 0 is the closed cover, 1 the first page, 1.5
/// the first page half way over. Pure, so the tests read it.
enum PageTurning {
    /// Where the page is while the finger is down: it follows one to one, one page per drag, and resists past
    /// either end of the book.
    static func position(from page: Int, translation: CGFloat, width: CGFloat, last: Int) -> Double {
        guard width > 0 else { return Double(page) }
        let at = Double(page) + min(1, max(-1, Double(-translation / width)))
        if at < 0 { return -give(-at) }
        if at > Double(last) { return Double(last) + give(at - Double(last)) }
        return at
    }

    /// The page the book settles on when the finger lifts, from where the drag was going (`predicted`): the
    /// next or the previous one, or back.
    static func target(from page: Int, translation: CGFloat, predicted: CGFloat, width: CGFloat, last: Int) -> Int {
        let step = predicted < -width / 2 ? 1 : predicted > width / 2 ? -1 : 0
        return min(last, max(0, page + step))
    }

    /// Less and less movement for the same pull, 0.12 of a page at most.
    private static func give(_ pull: Double) -> Double { 0.12 * (1 - exp(-2 * pull)) }
}

/// One leaf turning on the spine: flat at 0, over at 1. Past the upright its blank back shows. It darkens as
/// it leaves the light. With Reduce Motion it fades instead.
private struct PageTurn: ViewModifier, Animatable {
    var turn: Double
    var width: CGFloat
    var fades: Bool
    nonisolated var animatableData: Double { get { turn } set { turn = newValue } }

    func body(content: Content) -> some View {
        let t = min(1, max(0, turn))
        if fades {
            content.opacity(1 - t)
        } else {
            content
                .overlay {
                    ZStack {
                        if t > 0.5 { YearBookCover.cloth }
                        Color.black.opacity(0.42 * sin(.pi * t))
                    }
                    .clipShape(YearBookCover.shape(width))
                    .allowsHitTesting(false)
                }
                .rotation3DEffect(.degrees(-180 * t), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.38)
                .opacity(t > 0.995 ? 0 : 1)
        }
    }
}

/// A year as a small booklet: a cover with the year's own routes, then a page per figure, turned with a swipe,
/// a tap or the arrow keys. Each page's drawing draws itself once, as the page lands. Everything is made on
/// the device; nothing leaves it unless the traveller shares a page.
struct YearBookView: View {
    var store: PassportStore
    var year: Int
    var lookup: (String) -> Airport?
    var onClose: () -> Void

    @State private var review: YearInReview?
    /// The page the book rests on, or is settling on.
    @State private var page = 0
    @State private var position = 0.0
    /// Pages whose drawing is done, or under way.
    @State private var drawn: Set<Int> = []
    /// Goes up when a page comes to rest.
    @State private var landings = 0
    /// A drag that started sideways turns pages; one that started up or down is left to the system.
    @State private var sideways: Bool?
    @State private var touched = false
    @FocusState private var focused: Bool
    @Environment(\.units) private var units
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The table the book lies on: warm paper by day, black by night.
    static let table = Color(light: 0xE8E4DB, dark: 0x050506)
    private static let settle = Animation.spring(duration: 0.45, bounce: 0)
    private static let draw = Animation.easeOut(duration: 0.9)

    private var cards: [YearInReview.Card] { review?.cards ?? [] }
    private var last: Int { cards.count }
    private var cover: YearCover { store.covers.first { $0.year == year } ?? YearCover(year: year, routes: []) }

    var body: some View {
        GeometryReader { geo in
            let scale = min((geo.size.width - 44) / YearInReviewCard.size.width,
                            (geo.size.height - 24) / YearInReviewCard.size.height, 1.2)
            let width = max(1, YearInReviewCard.size.width * scale)
            book(width: width)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(turning(width: width))
        }
        .safeAreaInset(edge: .top, spacing: 0) { bar }
        .scaledPadding(.bottom, 12)
        .background { Self.table.ignoresSafeArea() }
        .sensoryFeedback(.impact(weight: .light), trigger: landings)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.rightArrow, .space]) { _ in turn(by: 1) ? .handled : .ignored }
        .onKeyPress(.leftArrow) { turn(by: -1) ? .handled : .ignored }
        .task(id: year) { await open() }
    }

    // MARK: The book

    private func book(width: CGFloat) -> some View {
        let height = width * YearBookCover.aspect
        return ZStack {
            // One shadow for the whole book: on the leaves it would add up.
            YearBookCover.shape(width).fill(YearInReviewCard.paper)
                .frame(width: width, height: height)
                .shadow(color: .black.opacity(0.22), radius: 24, y: 16)
                .zIndex(-10)
            // The pages still to come, as the edge of the block.
            ForEach(1..<4) { i in
                if last - page >= i {
                    YearBookCover.shape(width)
                        .fill(Color(white: 0.24 - Double(i) * 0.04))
                        .frame(width: width, height: height - CGFloat(i) * 5)
                        .offset(x: CGFloat(i) * 2.5)
                        .zIndex(-Double(i))
                }
            }
            ForEach(max(0, page - 1)...min(last, page + 2), id: \.self) { i in
                leaf(i, width: width)
                    .overlay(alignment: .leading) {
                        // The shadow of the leaf above, while it lifts.
                        LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: width * 0.6)
                            .opacity(min(1, max(0, 1 - (position - Double(i - 1)))))
                            .clipShape(YearBookCover.shape(width))
                            .allowsHitTesting(false)
                    }
                    .modifier(PageTurn(turn: position - Double(i), width: width, fades: reduceMotion))
                    .zIndex(Double(last - i))
                    .accessibilityHidden(i != page)
            }
        }
        .frame(width: width, height: height)
        // Pulled past the cover, the whole book gives a little.
        .offset(x: reduceMotion ? 0 : -min(0, position) * width * 0.5)
        .onTapGesture(coordinateSpace: .local) { turn(by: $0.x < width * 0.3 ? -1 : 1) }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func leaf(_ i: Int, width: CGFloat) -> some View {
        Group {
            if i == 0 {
                YearBookCover(cover: cover, lookup: lookup, width: width)
            } else if let review, cards.indices.contains(i - 1) {
                let scale = width / YearInReviewCard.size.width
                YearInReviewCard(card: cards[i - 1], review: review, unit: units.distance, lookup: lookup, forSharing: false)
                    .environment(\.artProgress, drawn.contains(i) ? 1 : 0)
                    .scaleEffect(scale)
                    .frame(width: width, height: width * YearBookCover.aspect)
                    .clipShape(YearBookCover.shape(width))
                    .overlay { YearBookCover.shape(width).stroke(.white.opacity(0.07), lineWidth: 0.7) }
                    .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("yearBook.page.\(i)")
        .accessibilityAdjustableAction { turn(by: $0 == .increment ? 1 : -1) }
    }

    // MARK: Turning

    private func turning(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { drag in
                if sideways == nil { sideways = abs(drag.translation.width) > abs(drag.translation.height) }
                guard sideways == true else { return }
                touched = true
                let at = PageTurning.position(from: page, translation: drag.translation.width, width: width, last: last)
                // Short, so a page caught in mid turn glides to the finger instead of jumping.
                withAnimation(.interactiveSpring(response: 0.12, dampingFraction: 1)) { position = at }
            }
            .onEnded { drag in
                defer { sideways = nil }
                guard sideways == true else { return }
                go(to: PageTurning.target(from: page, translation: drag.translation.width,
                                          predicted: drag.predictedEndTranslation.width, width: width, last: last))
            }
    }

    @discardableResult private func turn(by step: Int) -> Bool {
        let to = page + step
        guard (0...last).contains(to) else { return false }
        touched = true
        go(to: to)
        return true
    }

    private func go(to target: Int) {
        let turned = target != page
        page = target
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Self.settle, completionCriteria: .logicallyComplete) {
            position = Double(target)
        } completion: {
            if turned { landings += 1 }
        }
        guard !drawn.contains(target) else { return }
        withAnimation(reduceMotion ? nil : Self.draw.delay(0.18)) { _ = drawn.insert(target) }
    }

    /// Works out the year away from the main thread, then lifts the cover a little, once, to show it opens.
    private func open() async {
        page = 0; position = 0; drawn = []
        let flights = store.allFlights, year = year
        let made = await Task.detached(priority: .userInitiated) { YearInReview.make(flights, year: year, now: .now) }.value
        guard !Task.isCancelled else { return }
        review = made
        focused = true
        guard !reduceMotion, made != nil else { return }
        try? await Task.sleep(for: .milliseconds(650))
        guard !Task.isCancelled, !touched else { return }
        withAnimation(.smooth(duration: 0.4)) { position = 0.09 } completion: {
            if !touched { withAnimation(.smooth(duration: 0.4)) { position = 0 } }
        }
    }

    // MARK: Bar

    private var bar: some View {
        HStack {
            RoundButton(systemImage: "xmark", label: "Close", action: onClose)
            Spacer()
            if let review {
                Menu {
                    if page > 0 {
                        let image = YearInReviewImage(card: cards[page - 1], review: review, unit: units.distance)
                        ShareLink(item: image, preview: SharePreview(Text(verbatim: YearInReviewFacts.kicker(review)))) {
                            Label("Share Page", systemImage: "square.and.arrow.up")
                        }
                    }
                    ShareLink(items: cards.map { YearInReviewImage(card: $0, review: review, unit: units.distance) },
                              preview: { _ in SharePreview(Text(verbatim: YearInReviewFacts.kicker(review))) }) {
                        Label("Share All \(cards.count)", systemImage: "square.stack")
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .roundGlass()
                .accessibilityLabel("Share")
            }
        }
        .scaledPadding(.horizontal, 16)
        .scaledPadding(.vertical, 8)
    }
}

#if DEBUG
/// The booklet over the seed history.
struct YearBookPreview: View {
    var year = 2025
    @State private var store: PassportStore?

    var body: some View {
        Group {
            if let store { YearBookView(store: store, year: year, lookup: PreviewData.airport) {} } else { ProgressView() }
        }
        .task { store = await PassportPreview.makeStore(.full) }
    }
}

#Preview("Year book, light") { YearBookPreview().preferredColorScheme(.light) }
#Preview("Year book, dark") { YearBookPreview().preferredColorScheme(.dark) }
#endif
