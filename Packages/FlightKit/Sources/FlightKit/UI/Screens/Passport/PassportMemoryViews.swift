import SwiftUI

/// A journal cover ready to draw: its thumbnail decoded once, not on every render.
struct CoverImage: Identifiable {
    var cover: JournalCover
    var image: CGImage
    var id: PastFlight.ID { cover.id }

    init?(_ cover: JournalCover?) {
        guard let cover, let image = JournalPhotoViewer.decode(cover.thumbnail) else { return nil }
        self.cover = cover; self.image = image
    }
}

/// "1 year ago this week", "Paris to San Francisco": a past flight the Passport brings back, with its first
/// journal photo when it has one, else the airline's mark. Opens the flight.
struct MemoryCard: View {
    var flight: PastFlight
    var from: String
    var to: String
    var image: CGImage?
    var now: Date
    var onOpen: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 56
    /// The other Passport cards' corners.
    private static let radius: CGFloat = 20

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 14) {
                if let image {
                    PhotoTile(image: image, side: side)
                } else {
                    PastFlightMark(flight: flight, decorative: true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: PassportMemories.ago(flight, now: now))
                        .scaledFont(15)
                        .foregroundStyle(Theme.secondary)
                    RouteText(from: from, to: to)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .scaledPadding(.all, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        }
        .buttonStyle(CardPressStyle(cornerRadius: Self.radius))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("passport.memory")
    }
}

/// The journal photos of the chosen period, one per flight, newest first, with the city it landed in. A tap
/// opens the flight, where the rest of its photos are.
struct PhotoStrip: View {
    var covers: [CoverImage]
    var city: (String) -> String
    var onOpen: (PastFlight) -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 112

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(covers) { item in
                    let flight = item.cover.flight
                    let to = city(flight.destinationIcao)
                    Button { onOpen(flight) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PhotoTile(image: item.image, side: side)
                            Text(verbatim: to)
                                .scaledFont(13, weight: .medium)
                                .foregroundStyle(Theme.primary)
                                .lineLimit(1)
                                .frame(width: side, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: ScreenFormat.route(city(flight.originIcao), to)))
                    .accessibilityValue(Text(verbatim: TravelJournalFacts.count(item.cover.count)))
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("passport.photos")
    }
}

private struct PhotoTile: View {
    var image: CGImage
    var side: CGFloat

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .scaledToFill()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
    }
}

#if DEBUG
#Preview("Memory") {
    MemoryCard(flight: PastFlight(date: PreviewData.now.addingTimeInterval(-365 * 86_400), ident: "AF84", originIcao: "LFPG",
                                  destinationIcao: "KSFO", airline: "AFR", distanceKm: 8_950),
               from: "Paris", to: "San Francisco", image: nil, now: PreviewData.now) {}
        .padding()
        .background(Theme.background)
}
#endif
