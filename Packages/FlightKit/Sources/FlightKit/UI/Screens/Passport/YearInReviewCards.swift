import CoreTransferable
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// One page of the year's booklet, laid out at 360 x 640 points (9:16) and rendered at 3x into a 1080 x 1920
/// story image when it is shared. Fixed type sizes: the image is the same whatever the phone's text size. Every
/// page is built alike, a drawing over one figure, so the figure stays put while the pages turn. Line art on
/// flat ink, amber and warm white; no gradient, no glow.
struct YearInReviewCard: View {
    var card: YearInReview.Card
    var review: YearInReview
    var unit: DistanceUnit
    var lookup: (String) -> Airport? = PassportStore.bundledAirports
    /// A shared image leaves the booklet: it says whose figures they are, and which year.
    var forSharing = true

    static let size = CGSize(width: 360, height: 640)
    /// Warm white on ink, one amber accent.
    static let paper = Color(red: 0x0E / 255, green: 0x0F / 255, blue: 0x12 / 255)
    static let ink = Color(red: 0xF4 / 255, green: 0xF1 / 255, blue: 0xEA / 255)
    static let soft = ink.opacity(0.62)
    static let rule = ink.opacity(0.16)
    static let gold = Color(red: 0xE8 / 255, green: 0xA8 / 255, blue: 0x4A / 255)
    /// The drawing's frame.
    static let art = CGSize(width: 304, height: 236)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.opacity(forSharing ? 1 : 0)
            art
                .frame(width: Self.art.width, height: Self.art.height)
                .padding(.top, 26)
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.top, 22)
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 28)
        .padding(.top, 34)
        .padding(.bottom, 26)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Self.paper)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Drawings

    @ViewBuilder private var art: some View {
        switch card {
        case .flights: RouteArt(routes: review.routes, lookup: lookup)
        case .time: MonthDial(minutes: review.minutesByMonth)
        case .places: StampSheet(stamps: review.stamps, lookup: lookup)
        case .longest:
            if let l = review.longest {
                RouteArt(routes: [.init(originIcao: l.originIcao, destinationIcao: l.destinationIcao, flights: 1)], lookup: lookup)
            }
        case .delays: LostDial(minutes: review.delayLostMinutes)
        case .favorite: AircraftDrawing(type: review.topAircraft.flatMap { ReferenceData.bundled().type($0.type) })
        }
    }

    // MARK: Figures

    @ViewBuilder private var content: some View {
        switch card {
        case .flights:
            figure(PassportFacts.count(review.flights))
            label(YearInReviewFacts.flights(review.flights))
            detail(TravelFacts.distance(review.distanceKm, unit), YearInReviewFacts.laps(review.earthLaps))
        case .time:
            let t = YearInReviewFacts.time(review.flightMinutes)
            figure(t.value)
            label(t.caption)
            if let long = YearInReviewFacts.longHauls(review.longHaul) {
                detail(long, YearInReviewFacts.days(review.flightMinutes))
            }
        case .places:
            figure(PassportFacts.count(review.countries.count))
            label(YearInReviewFacts.countries(review.countries.count))
            detail(YearInReviewFacts.airports(review.airports.count), nil)
        case .longest:
            if let l = review.longest {
                figure(PassportLists.code(l.originIcao, lookup: lookup) + "\u{2009}\u{2013}\u{2009}"
                       + PassportLists.code(l.destinationIcao, lookup: lookup), size: 62)
                label(YearInReviewFacts.longestTitle)
                detail(TravelFacts.distance(l.distanceKm, unit),
                       [PassportFacts.spacedIdent(l.ident), l.minutes.map(YearInReviewFacts.duration)]
                           .compactMap { $0 }.joined(separator: "  \u{00B7}  "))
            }
        case .delays:
            let lost = YearInReviewFacts.lost(review.delayLostMinutes)
            figure(lost.value, size: 76)
            label(lost.caption)
            if let p = review.punctual {
                detail(ReferenceData.bundled().airline(p.airline)?.name ?? p.airline, YearInReviewFacts.punctual(p))
            } else {
                detail(nil, YearInReviewFacts.timed(review.timedFlights))
            }
        case .favorite:
            if let a = review.topAircraft {
                figure(ReferenceData.bundled().type(a.type)?.name ?? a.type, size: 46)
                label(YearInReviewFacts.aircraftTitle + "  \u{00B7}  " + YearInReviewFacts.times(a.flights))
            }
            if let r = review.topRoute, r.flights >= 2 {
                detail(city(r.originIcao) + " \u{2192} " + city(r.destinationIcao),
                       YearInReviewFacts.routeTitle + "  \u{00B7}  " + YearInReviewFacts.times(r.flights))
            }
        }
    }

    // MARK: Parts

    private var header: some View {
        HStack {
            Text(verbatim: YearInReviewFacts.footer).foregroundStyle(Self.soft)
            Spacer()
            Text(verbatim: YearInReviewFacts.kicker(review)).foregroundStyle(Self.gold)
        }
        .font(.system(size: 13, weight: .medium))
        .accessibilityHidden(!forSharing)
    }

    private var footer: some View {
        Text(verbatim: "\((review.cards.firstIndex(of: card) ?? 0) + 1)")
            .font(.system(size: 13, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Self.soft)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityHidden(true)
    }

    /// The page's one figure. One line height for every size, so what follows sits at the same place.
    private func figure(_ s: String, size: CGFloat = 104) -> some View {
        Text(verbatim: s)
            .font(.system(size: size, weight: size > 80 ? .ultraLight : .thin))
            .tracking(size > 80 ? -3 : -1.5)
            .monospacedDigit()
            .foregroundStyle(Self.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(height: 104, alignment: .bottomLeading)
    }

    private func label(_ s: String) -> some View {
        Text(verbatim: s)
            .font(.system(size: 19))
            .foregroundStyle(Self.soft)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.top, 2)
    }

    private func detail(_ title: String?, _ line: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title {
                Text(verbatim: title).font(.system(size: 24, weight: .medium)).foregroundStyle(Self.ink)
            }
            if let line {
                Text(verbatim: line).font(.system(size: 16)).foregroundStyle(Self.soft)
            }
        }
        .lineLimit(2)
        .minimumScaleFactor(0.7)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 26)
    }

    private func city(_ icao: String) -> String { lookup(icao)?.city ?? icao }
}

/// The year's aircraft in line, nose to the left, on a hairline of ground.
private struct AircraftDrawing: View {
    var type: AircraftType?
    @Environment(\.artProgress) private var progress

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            AircraftSideView(type: type, style: .blueprint)
                .frame(maxWidth: .infinity)
                .mask(alignment: .leading) {
                    GeometryReader { geo in Rectangle().frame(width: geo.size.width * progress) }
                }
            Rectangle().fill(YearInReviewCard.gold).frame(height: 1)
                .scaleEffect(x: progress, anchor: .leading)
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Rendering and sharing

/// Turns the cards into story images on the device.
enum YearInReviewRender {
    /// Points to pixels: 360 x 640 at 3x is 1080 x 1920.
    static let scale: CGFloat = 3

    @MainActor static func image(_ card: YearInReview.Card, review: YearInReview, unit: DistanceUnit) -> CGImage? {
        let renderer = ImageRenderer(content: YearInReviewCard(card: card, review: review, unit: unit))
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(YearInReviewCard.size)
        return renderer.cgImage
    }

    /// PNG bytes of `image`, nil when it cannot be encoded.
    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}

/// One page for the share sheet: a PNG drawn only when the receiver asks for it.
struct YearInReviewImage: Transferable, Identifiable, Sendable {
    var card: YearInReview.Card
    var review: YearInReview
    var unit: DistanceUnit
    var id: String { card.rawValue }

    struct RenderFailed: Error {}

    @MainActor func png() throws -> Data {
        guard let image = YearInReviewRender.image(card, review: review, unit: unit),
              let data = YearInReviewRender.png(image) else { throw RenderFailed() }
        return data
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try await $0.png() }
            .suggestedFileName { YearInReviewFacts.fileName($0.card, year: $0.review.year) }
    }
}
