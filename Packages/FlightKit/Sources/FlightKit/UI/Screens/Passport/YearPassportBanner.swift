import SwiftUI

/// When My Flights offers the year's passport: in December for the year that ends, in January for the one that
/// just did. The Passport tab keeps it all year.
enum YearPassportSeason {
    static func year(at now: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Int? {
        let c = calendar.dateComponents([.year, .month], from: now)
        guard let year = c.year, let month = c.month else { return nil }
        return month == 12 ? year : month == 1 ? year - 1 : nil
    }
}

/// "Your 2026 Passport" over the passport and its boarding passes: opens the year's passport. With `onDismiss`
/// a cross puts it away (My Flights); the Passport tab keeps it.
struct YearPassportBanner: View {
    var year: Int
    /// The year is not over, or was never opened: it wears "New".
    var isNew: Bool
    var onDismiss: (() -> Void)? = nil
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    if isNew {
                        Text("New").textCase(.uppercase)
                            .scaledFont(12, weight: .semibold)
                            .tracking(0.6)
                            .foregroundStyle(Theme.secondary)
                            .scaledPadding(.horizontal, 8)
                            .scaledPadding(.vertical, 3)
                            .overlay(Capsule().strokeBorder(Theme.secondary.opacity(0.45), lineWidth: 1))
                    }
                    Text(verbatim: YearInReviewFacts.title(year)).scaledFont(18, weight: .semibold).foregroundStyle(Theme.primary)
                    Text("Your map, your miles and a few secrets inside.")
                        .scaledFont(14)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .scaledPadding(.vertical, 16)
                // The picture's place, whatever the text size.
                Spacer(minLength: 138)
            }
            .scaledPadding(.leading, 16)
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
            .background(Theme.card)
            .overlay(alignment: .topTrailing) {
                PassportStack(year: year, height: 158).offset(x: 14, y: 16)
                    .fullPageSource(.yearPassport(year))
            }
            .clipShape(RoundedRectangle(cornerRadius: PassportCard.radius, style: .continuous))
        }
        .buttonStyle(CardPressStyle(cornerRadius: PassportCard.radius))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier((onDismiss == nil ? "passport.year." : "myFlights.passport.") + String(year))
        .overlay(alignment: .topTrailing) {
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark").scaledFont(12, weight: .semibold).foregroundStyle(Theme.secondary)
                        .frame(width: 26, height: 26).background(Circle().fill(Theme.background.opacity(0.7)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .minTapTarget(shape: Circle())
                .accessibilityLabel(Text("Hide"))
                .accessibilityIdentifier("passport.banner.hide")
                .scaledPadding(.all, 2)
            }
        }
    }
}
