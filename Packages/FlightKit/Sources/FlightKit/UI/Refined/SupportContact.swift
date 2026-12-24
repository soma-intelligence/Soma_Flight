import SwiftUI

// Contract
// - Name: `SupportContact` (the address and a mail draft), `ContactSupportLink` (the quiet link under an
//   error the user cannot fix alone).
// - Use: under errors that are on our side (the server down, data it could not read, a sign-in that keeps
//   failing), never under offline or a typo, where the user's own fix comes first.
// - States: rest; after a tap with no mail app, "Address copied" in place of the link's hint.
// - A11y: one button; its hint says it writes to support.

/// Where users write when something is broken on our side.
public enum SupportContact {
    public static let address = "support@somalabs.me"

    /// A mail draft to support with `subject`, percent-encoded.
    public static func mailURL(subject: String) -> URL {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = subject.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: "mailto:\(address)?subject=\(encoded)")!
    }

    /// The subject of a mail about an error: "Soma Flight problem: Flight data is temporarily unavailable".
    public static func subject(for problem: String) -> String { "Soma Flight problem: \(problem)" }

    /// The subject of a report about a friend's name or photo. The account id lets support find it.
    public static func reportSubject(friend id: UUID) -> String { "Soma Flight report: \(id.uuidString.lowercased())" }
}

/// "Contact Support" in the accent colour: opens a mail draft; with no mail app the address goes to the
/// pasteboard and the link says so.
public struct ContactSupportLink: View {
    var subject: String
    var title: String
    @Environment(\.openURL) private var openURL
    @State private var copied = false

    public init(subject: String, title: String = "Contact Support") { self.subject = subject; self.title = title }

    public var body: some View {
        Button {
            openURL(SupportContact.mailURL(subject: subject)) { accepted in
                guard !accepted else { return }
                Pasteboard.copy(SupportContact.address)
                copied = true
            }
        } label: {
            Label {
                Text(ui: copied ? Self.copiedText : title)
            } icon: {
                Image(systemName: copied ? "doc.on.doc" : "envelope")
            }
            .scaledFont(14, weight: .semibold)
            .foregroundStyle(Theme.accentText)
            .contentTransition(.opacity)
            .minTapTarget()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(ui: "Writes to support about this problem"))
    }

    static let copiedText = "Address copied: support@somalabs.me"
}
