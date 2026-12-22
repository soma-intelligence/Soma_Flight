import SwiftUI

/// The page a Passport card opens, chosen by `page`. The iOS shell presents it full screen over the
/// sheet, the Mac shell as a sheet over the window; both pass `onClose` to clear `HomeModel.fullPage`.
public struct FullPageView: View {
    var page: FullPage
    @Bindable var store: PassportStore
    var lookup: (String) -> Airport?
    var onClose: () -> Void

    public init(page: FullPage, store: PassportStore, lookup: @escaping (String) -> Airport? = { _ in nil },
                onClose: @escaping () -> Void) {
        self.page = page; self.store = store; self.lookup = lookup; self.onClose = onClose
    }

    public var body: some View {
        switch page {
        case .passport: FullPassportView(store: store, lookup: lookup, onClose: onClose)
        case .delays: DelayStatsView(store: store, lookup: lookup, onClose: onClose)
        case .aircraftStats: AircraftStatsView(store: store, onClose: onClose)
        case .yearPassport(let year): YearPassportView(store: store, year: year, lookup: lookup, onClose: onClose)
        }
    }
}

/// What every full page shares: a top bar (close at the left, the title centred, share at the right),
/// the year chips, then the hero and the sections, scrolling, on the page's own colour. Share hands
/// over the hero rendered as an image (the whole page is not rendered yet), made only when the share
/// sheet asks for it: rendering it as the page opened cost a frame or two of the opening zoom, and again
/// on every year the chips passed over.
struct FullPageChrome<Hero: View, Content: View>: View {
    var title: String
    @Binding var year: Int?
    var years: [Int]
    var scheme: ColorScheme
    var page: Color
    var onClose: () -> Void
    /// The top bar's own colour (the Passport's violet bar); the page colour when nil.
    var bar: Color? = nil
    /// Paints the sections full width under the hero (the Passport's dark sections); nil keeps the page.
    var sectionBackground: Color? = nil
    /// The hero's side margin; 0 lets a panel run edge to edge.
    var heroInset: CGFloat = 16
    /// The unselected year chips' text.
    var chipInk: Color = Theme.secondary
    /// The chosen year chip's fill.
    var chipFill: Color = Theme.pill
    /// The close and share circles' fill; the grey round button fill when nil.
    var buttonFill: Color? = nil
    /// Painted behind the top bar and the year chips as one piece, under the status bar; when nil each
    /// takes its own colour (`bar`, then `page`).
    var header: AnyView? = nil
    /// A slim bar (smaller buttons and title, tighter chips) of frosted glass tinted with `page`, over
    /// the content, which scrolls under it.
    var frosted = false
    @ViewBuilder var hero: Hero
    @ViewBuilder var content: Content

    @State private var position = ScrollPosition(edge: .top)
    @Environment(\.units) private var units
    @Environment(\.displayScale) private var displayScale
    @Environment(\.metricsScale) private var scale

    var body: some View {
        Group {
            if frosted {
                scroll
                    .safeAreaInset(edge: .top, spacing: 0) {
                        bars
                            .background {
                                ZStack(alignment: .bottom) {
                                    Rectangle().fill(.ultraThinMaterial)
                                    (bar ?? page).opacity(0.55)
                                    Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5)
                                }
                                .ignoresSafeArea(edges: .top)
                            }
                    }
            } else {
                VStack(spacing: 0) {
                    bars
                    scroll
                }
            }
        }
        .background(page.ignoresSafeArea())
        .environment(\.colorScheme, scheme)
        #if DEBUG
        // Screenshot runs: `-scrollY <points>` opens the page scrolled that far.
        .task {
            let y = UserDefaults.standard.double(forKey: "scrollY")
            guard y > 0 else { return }
            try? await Task.sleep(for: .milliseconds(600))
            position.scrollTo(y: y)
        }
        #endif
    }

    /// The top bar and the year chips.
    private var bars: some View {
        VStack(spacing: 0) {
            topBar
                .scaledPadding(.horizontal, 16)
                .scaledPadding(.top, frosted ? 2 : 8)
                .scaledPadding(.bottom, frosted ? 6 : 10)
                .background { if header == nil && !frosted { (bar ?? page).ignoresSafeArea(edges: .top) } }
            if !years.isEmpty {
                YearChips(years: years, selection: $year, fill: chipFill, ink: chipInk, compact: frosted)
                    .scaledPadding(.top, frosted ? 0 : (bar == nil ? 0 : 10))
                    .scaledPadding(.bottom, frosted ? 8 : 10)
                    .frame(maxWidth: .infinity)
                    .background { if header == nil && !frosted { page } }
            }
        }
        .background { if let header { header.ignoresSafeArea(edges: .top) } }
    }

    private var scroll: some View {
        ScrollView {
            if let sectionBackground {
                VStack(alignment: .leading, spacing: 0) {
                    hero.scaledPadding(.horizontal, heroInset)
                    VStack(alignment: .leading, spacing: 0) { content }
                        .scaledPadding(.bottom, 40)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(sectionBackground)
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    hero
                    content
                }
                .scaledPadding(.horizontal, 16)
                .scaledPadding(.top, 4)
                .scaledPadding(.bottom, 40)
            }
        }
        .scrollPosition($position)
        // Pulled past either end, the scroll view shows the colour of the end it is pulled from.
        .background {
            if let sectionBackground {
                VStack(spacing: 0) { page; sectionBackground }.ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private var buttonSide: CGFloat { frosted ? 36 : 44 }

    private var topBar: some View {
        ZStack {
            Text(ui: title)
                .scaledFont(frosted ? 16 : 17, weight: .semibold)
                .foregroundStyle(Theme.primary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            HStack {
                RoundButton(systemImage: "xmark", label: "Close", fill: buttonFill, side: buttonSide, action: onClose)
                Spacer()
                ShareLink(item: SectionSnapshot(source: SectionRenderer(page: { AnyView(shareCard) },
                                                                        scale: max(displayScale, 2))),
                          preview: SharePreview(title, image: Image(systemName: "square.and.arrow.up"))) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: Theme.metric(buttonSide * 0.41, scale), weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .frame(width: Theme.metric(buttonSide, scale), height: Theme.metric(buttonSide, scale))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .roundGlass(tint: buttonFill)
                .accessibilityLabel("Share")
            }
        }
    }

    /// The hero at phone width on the page's colour: what Share hands over, as it is when asked for.
    private var shareCard: some View {
        hero
            .frame(width: 361)
            .padding(16)
            .background(page)
            .environment(\.units, units)
            .environment(\.colorScheme, scheme)
    }
}

// MARK: - Zoom from the card

public extension EnvironmentValues {
    /// The namespace the shell's full page cover zooms in, from the Passport card that opened it; nil
    /// presents without the zoom (the Mac's sheet, previews).
    @Entry var fullPageZoom: Namespace.ID?
}

extension View {
    /// Marks a Passport card as where its page zooms out of, when the shell set `fullPageZoom`.
    @ViewBuilder func fullPageSource(_ page: FullPage) -> some View {
        modifier(FullPageSource(page: page))
    }

    /// The cover's side of the zoom: the page grows out of its card.
    @ViewBuilder public func fullPageZoom(_ page: FullPage, in namespace: Namespace.ID?) -> some View {
        #if os(iOS)
        if let namespace { navigationTransition(.zoom(sourceID: page, in: namespace)) } else { self }
        #else
        self
        #endif
    }
}

private struct FullPageSource: ViewModifier {
    var page: FullPage
    @Environment(\.fullPageZoom) private var namespace

    func body(content: Content) -> some View {
        #if os(iOS)
        if let namespace { content.matchedTransitionSource(id: page, in: namespace) } else { content }
        #else
        content
        #endif
    }
}
