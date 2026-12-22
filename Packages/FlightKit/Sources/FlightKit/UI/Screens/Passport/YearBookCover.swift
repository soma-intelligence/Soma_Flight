import SwiftUI

/// The cover of a year's booklet: black cloth, the year, and the year's own routes stamped in foil. Drawn at
/// any width, from the shelf to the full page, so the small one grows into the large one.
struct YearBookCover: View {
    var cover: YearCover
    var lookup: (String) -> Airport?
    var width: CGFloat

    static let aspect = YearInReviewCard.size.height / YearInReviewCard.size.width
    static let cloth = Color(red: 0x23 / 255, green: 0x25 / 255, blue: 0x2D / 255)
    static let foil = LinearGradient(stops: [.init(color: Color(red: 0xF6 / 255, green: 0xDD / 255, blue: 0xB0 / 255), location: 0),
                                             .init(color: YearInReviewCard.gold, location: 0.42),
                                             .init(color: Color(red: 0xC0 / 255, green: 0x84 / 255, blue: 0x34 / 255), location: 0.72),
                                             .init(color: Color(red: 0xF2 / 255, green: 0xCF / 255, blue: 0x92 / 255), location: 1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Square at the spine, round at the edge a thumb opens.
    static func shape(_ width: CGFloat) -> UnevenRoundedRectangle {
        let spine = max(2, width * 0.018), edge = max(5, width * 0.07)
        return UnevenRoundedRectangle(topLeadingRadius: spine, bottomLeadingRadius: spine,
                                      bottomTrailingRadius: edge, topTrailingRadius: edge, style: .continuous)
    }

    var body: some View {
        let u = width / YearInReviewCard.size.width
        let small = width < 200
        ZStack(alignment: .bottomLeading) {
            Self.cloth
            // The hinge the cover folds on.
            HStack(spacing: 0) {
                Rectangle().fill(.black.opacity(0.35)).frame(width: max(1, 2 * u))
                Rectangle().fill(.white.opacity(0.07)).frame(width: max(0.5, 1 * u))
                Spacer(minLength: 0)
            }
            .padding(.leading, 22 * u)
            signature(lineWidth: small ? 0.9 : 1.6, stop: small ? 1.6 : 3)
                .padding(EdgeInsets(top: 104 * u, leading: 56 * u, bottom: 216 * u, trailing: 38 * u))
            Text(verbatim: String(cover.year))
                .font(.system(size: 88 * u, weight: small ? .light : .ultraLight))
                .tracking(-2 * u)
                .monospacedDigit()
                .fixedSize()
                .padding(.leading, 48 * u)
                .padding(.bottom, 34 * u)
            if !small {
                Text(verbatim: YearInReviewFacts.footer)
                    .font(.system(size: 12 * u, weight: .medium))
                    .tracking(5 * u)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.leading, 54 * u)
                    .padding(.top, 44 * u)
            }
        }
        .foregroundStyle(Self.foil)
        .frame(width: width, height: width * Self.aspect)
        .clipShape(Self.shape(width))
        .overlay { Self.shape(width).stroke(.white.opacity(0.13), lineWidth: 0.7) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: String(cover.year)))
    }

    private func signature(lineWidth: CGFloat, stop: CGFloat) -> some View {
        Canvas { ctx, size in
            let routes = cover.routes.compactMap { line in
                lookup(line.a).flatMap { a in lookup(line.b).map { (CGPoint(x: a.lon, y: a.lat), CGPoint(x: $0.lon, y: $0.lat)) } }
            }
            let drawing = RouteSignature.drawing(routes, in: CGRect(origin: .zero, size: size).insetBy(dx: stop + 1, dy: stop + 1))
            let foil = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [.init(color: Color(red: 0xF6 / 255, green: 0xDD / 255, blue: 0xB0 / 255), location: 0),
                                 .init(color: YearInReviewCard.gold, location: 0.5),
                                 .init(color: Color(red: 0xC0 / 255, green: 0x84 / 255, blue: 0x34 / 255), location: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height))
            ctx.stroke(drawing.lines, with: foil, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            for p in drawing.stops {
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - stop, y: p.y - stop, width: 2 * stop, height: 2 * stop)), with: foil)
            }
        }
    }
}

// MARK: - On the Passport tab

/// The years as booklets side by side. Each one opens into its year.
struct YearShelf: View {
    var covers: [YearCover]
    var lookup: (String) -> Airport?
    var onOpen: (Int) -> Void
    /// On an iPhone the fifth cover shows its edge, so the row reads as one that scrolls.
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 78

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(covers) { cover in
                    Button { onOpen(cover.year) } label: {
                        YearBookCover(cover: cover, lookup: lookup, width: min(width, 118))
                    }
                    .buttonStyle(CardPressStyle(cornerRadius: 6))
                    .fullPageSource(.yearBook(cover.year))
                    .accessibilityLabel(Text(verbatim: YearInReviewFacts.entry(year: cover.year, soFar: false)))
                    .accessibilityIdentifier("passport.year.\(String(cover.year))")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}

/// The chosen year's booklet on one row.
struct YearBookRow: View {
    var cover: YearCover
    var title: String
    var lookup: (String) -> Airport?
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 16) {
                YearBookCover(cover: cover, lookup: lookup, width: 40)
                Text(verbatim: title).scaledFont(17, weight: .semibold).foregroundStyle(Theme.primary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").scaledFont(15, weight: .semibold).foregroundStyle(Theme.secondary)
            }
            .scaledPadding(.horizontal, 16)
            .scaledPadding(.vertical, 14)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: PassportCard.radius, style: .continuous))
        }
        .buttonStyle(CardPressStyle(cornerRadius: PassportCard.radius))
        .fullPageSource(.yearBook(cover.year))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("passport.year.\(String(cover.year))")
    }
}
