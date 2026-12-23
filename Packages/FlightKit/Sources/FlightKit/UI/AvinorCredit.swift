import SwiftUI

/// The line Avinor's terms ask for, next to its data: these words, in English, as a link to its site
/// (partner.avinor.no/en/services/flight-data, read 2026-12-22).
struct AvinorCredit: View {
    static let text = "Flight data from Avinor"
    static let url = URL(string: "https://www.avinor.no")!

    var body: some View {
        Link(destination: Self.url) {
            Text(verbatim: Self.text)
                .scaledFont(12, weight: .medium)
                .foregroundStyle(Theme.accentText)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }
}

#Preview {
    AvinorCredit().padding().background(Theme.background).preferredColorScheme(.dark)
}
