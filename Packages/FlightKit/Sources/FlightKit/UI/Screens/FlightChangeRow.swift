import SwiftUI

/// A single tappable route to the live flight or its cancellation kit.
struct FlightChangeRow: View {
    let flight: Flight
    let previousGate: String?
    let origin: Airport?
    let destination: Airport?
    @Environment(\.units) private var units
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let number = Format.ident(flight.ident)
        let route = ScreenFormat.route(origin?.city ?? flight.originCode, destination?.city ?? flight.destinationCode)
        let day = MyFlightRow.day(flight, origin: origin)
        let departure = DetailFacts.bestOut(flight).map { Format.airportClock($0, origin, units.clock) }
        let timing = [day, departure].compactMap { $0 }.joined(separator: " · ")
        let canceled = flight.status == .canceled
        let change: String = if let old = previousGate, let gate = flight.gateOrigin, !canceled {
            String(localized: "Gate changed from \(old) to \(gate)", bundle: .main)
        } else {
            UIText.localized("Canceled")
        }
        let action = UIText.localized("Rebooking options")
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: "\(number) · \(flight.originCode) → \(flight.destinationCode)")
                    .font(.headline)
                if canceled {
                    Text(ui: "Canceled").font(.subheadline.bold()).foregroundStyle(Theme.canceledText)
                    Text(verbatim: action).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accentText)
                } else if let gate = flight.gateOrigin {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        Text(ui: "Gate changed").font(.subheadline.weight(.semibold))
                        Text(verbatim: previousGate ?? "").strikethrough().foregroundStyle(Theme.secondary)
                        Text(verbatim: gate).font(.headline).foregroundStyle(Theme.gateInk)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.gateBadge, in: .rect(cornerRadius: 6))
                    }
                }
                if !timing.isEmpty {
                    Text(verbatim: timing).font(.footnote).monospacedDigit().foregroundStyle(Theme.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.secondary)
        }
        .foregroundStyle(Theme.primary)
        .multilineTextAlignment(.leading)
        .padding(12)
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius))
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [number, route, change, timing, canceled ? action : nil]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")))
    }
}
