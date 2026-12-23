import FlightActivityKit
import SwiftUI

/// The line Avinor's terms ask for, next to its data (`AvinorNotice`), as a link to its site.
struct AvinorCredit: View {
    var body: some View {
        Link(destination: AvinorNotice.url) {
            Text(verbatim: AvinorNotice.text)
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
