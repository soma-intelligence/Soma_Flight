import SwiftUI

// MARK: - Wording

/// The Friends screens' words, kept apart so tests can read them.
enum FriendFacts {
    /// "25m late" once a delay is worth saying (5 minutes or more); nil otherwise.
    static func lateText(_ f: Flight) -> String? {
        let delay: Duration? = switch f.status {
        case .departed, .enRoute, .landed, .arrived: f.arrivalDelay ?? f.departureDelay
        default: f.departureDelay
        }
        guard let d = delay else { return nil }
        let m = Int(d.components.seconds / 60)
        guard m >= 5 else { return nil }
        let span = DetailFacts.span(minutes: m)
        return Format.words("\(span) late")
    }

    /// "AF 84 · CDG to SFO".
    static func summary(_ f: Flight) -> String {
        "\(Format.ident(f.ident)) · \(f.originCode) to \(f.destinationCode)"
    }

    /// "AF 84 · Paris → San Francisco": the flight and its cities (codes when an airport is unknown).
    static func route(_ f: Flight, lookup: (String) -> Airport?) -> String {
        let from = lookup(f.originIcao)?.city ?? f.originCode, to = lookup(f.destinationIcao)?.city ?? f.destinationCode
        return "\(Format.ident(f.ident)) · \(from) → \(to)"
    }

    /// The short status under the route on a friend's row, and its colour: "Departs in 3h · 25m late",
    /// "Arrives 02:50 · 11m late" in the arrival airport's time (what a pickup needs), "Landed", "Canceled".
    static func when(_ f: Flight, now: Date, destination: Airport? = nil,
                     clock: TimeStyle = .h24) -> (text: String, color: Color) {
        switch f.status {
        case .canceled: return (Format.words("Canceled"), Theme.canceledText)
        case .diverted: return (Format.words("Diverted"), Theme.diverted)
        case .landed, .arrived: return (Format.words("Landed"), Theme.secondary)
        case .departed, .enRoute:
            let arrives = DetailFacts.bestIn(f).map { date -> String in
                let time = Format.airportClock(date, destination, clock)
                return f.actualIn ?? f.estimatedIn == nil ? Format.words("Scheduled arrival \(time)")
                    : Format.words("Arrives \(time)")
            }
            let place = f.status == .departed ? Format.words("Left the gate") : Format.words("In the air")
            return ([arrives ?? place, lateText(f)].compactMap { $0 }.joined(separator: " · "), f.delayTextColor)
        case .scheduled, .unknown:
            guard let out = DetailFacts.bestOut(f) else { return (Format.words("Scheduled"), f.delayTextColor) }
            let m = Int(out.timeIntervalSince(now) / 60)
            let left = span(m)
            let leaves = m <= 0 ? Format.words("Departing now") : Format.words("Departs in \(left)")
            return ([leaves, lateText(f)].compactMap { $0 }.joined(separator: " · "), f.delayTextColor)
        }
    }

    /// "Friends since June 2025".
    static func since(_ d: Date) -> String {
        let month = d.formatted(.dateTime.month(.wide).year().locale(FlightActivityDisplay.uiLocale))
        return Format.words("Friends since \(month)")
    }

    /// A wait in a few characters: "40 min", "1h 40m" (under 3 hours), "3h", "1 day", "4 days".
    static func span(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return Format.words("\(m) min") }
        if m < 24 * 60 {
            let h = m / 60, rest = m % 60
            return h < 3 && rest > 0 ? Format.words("\(h)h \(rest)m") : Format.words("\(h)h")
        }
        let d = m / (24 * 60)
        return d == 1 ? Format.words("1 day") : Format.words("\(d) days")
    }

    /// The friend code as VoiceOver reads it, one character at a time in its two groups:
    /// "K 7 M 2, X 9 Q P".
    static func spokenCode(_ code: String) -> String {
        let spaced = FriendsMe(friendCode: code).spacedCode
        return spaced.split(separator: " ").map { $0.map(String.init).joined(separator: " ") }.joined(separator: ", ")
    }

    /// What the code card shows before the code has loaded.
    static let codePlaceholder = "···· ····"

    /// The words that travel with an invitation link (and alone when no link could be made).
    static func inviteMessage(code: String?) -> String {
        let base = "Let's follow each other's flights on Soma Flight."
        guard let code else { return base }
        return "\(base) My friend code is \(FriendsMe(friendCode: code).spacedCode)."
    }

    /// The line under the QR sheet's title: how long the invitation lasts, from its own end date.
    static func qrBlurb(expiresAt: Date?, now: Date) -> String {
        let base = "Point another phone's camera here."
        guard let expiresAt else { return "\(base) The invitation works once." }
        let left = expiresAt.timeIntervalSince(now)
        let days = Int((left / 86_400).rounded(.up))
        let span = left <= 0 ? "it has expired" : days <= 1 ? "for 1 more day" : "for \(days) more days"
        return "\(base) The invitation works once, \(span)."
    }

    static let emptyTitle = "Fly apart, stay close"
    static let emptyText = "See each other's flights, only with the people you pick."
    static let quietTitle = "Nobody is flying soon"
    static let quietText = "No friend has a flight in the next 24 hours."
}

// MARK: - Avatar

/// A friend's round mark: their emoji, else their initials, on a soft colour of their own (the friends
/// colour without an id).
struct FriendAvatar: View {
    var name: String?
    var emoji: String?
    var size: CGFloat = 40
    /// Picks the friend's colour (`FriendAvatarText.tone`).
    var id: UUID?

    /// The soft colours avatars take, the friends colour first.
    static let tones: [Color] = [Theme.friend, Theme.accent, Theme.diverted, Theme.late, Theme.onTime, Theme.passportAccent]
    /// Friends' photos (`ProfileStore.friendPhotos`); a friend with one shows it instead of emoji or initials.
    @Environment(\.friendPhotos) private var photos

    var body: some View {
        let tone = Self.tones[FriendAvatarText.tone(id, count: Self.tones.count)]
        ZStack {
            Circle().fill(tone.opacity(0.2))
            if let id, let photo = Image.from(data: photos[id]) {
                photo.resizable().interpolation(.high).scaledToFill().clipShape(Circle())
            } else if let emoji, !emoji.isEmpty {
                Text(ui: emoji).font(.system(size: size * 0.52))
            } else {
                Text(FriendAvatarText.initials(name))
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    // The friend's colour stays in the disc; on it, only the text tone reads well.
                    .foregroundStyle(Theme.primary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Icon, title and grey line, with a switch: the friend page's settings rows.
struct FriendToggleRow: View {
    var icon: String
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool
    var last = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .scaledFont(17, weight: .medium)
                    .foregroundStyle(Theme.primary)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ui: title).scaledFont(17).foregroundStyle(Theme.primary)
                    if let subtitle {
                        Text(ui: subtitle).scaledFont(13).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Toggle(title, isOn: $isOn).labelsHidden().tint(Theme.accent)
            }
            .scaledPadding(.vertical, 12)
            .accessibilityElement(children: .combine)
            if !last { Hairline().scaledPadding(.leading, 40) }
        }
    }
}

// MARK: - Invitation answer

/// The sheet an opened invitation link shows: who sent it, what being friends means, Accept or Decline. A
/// link already used, expired, the user's own, or from a friend says so instead.
public struct FriendInviteSheet: View {
    var invite: PendingFriendInvite
    var onAnswer: (Bool) async -> APIError?
    var onClose: () -> Void
    @State private var working = false
    @State private var failure: APIError?

    public init(invite: PendingFriendInvite, onAnswer: @escaping (Bool) async -> APIError?, onClose: @escaping () -> Void) {
        self.invite = invite; self.onAnswer = onAnswer; self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 18) {
            HStack { Spacer(); RoundButton(systemImage: "xmark", label: "Close", action: onClose) }
            if let preview = invite.preview {
                FriendAvatar(name: preview.displayName, emoji: preview.emoji, size: 76)
                Text(title(preview))
                    .scaledFont(24, weight: .bold)
                    .foregroundStyle(Theme.primary)
                    .multilineTextAlignment(.center)
                Text(text(preview))
                    .scaledFont(16)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let failure { ErrorBanner(error: failure) }
                if preview.state == .open {
                    VStack(spacing: 10) {
                        Button { answer(true) } label: {
                            Text("Accept").scaledFont(17, weight: .semibold).foregroundStyle(.white)
                                .frame(maxWidth: .infinity).scaledPadding(.vertical, 14)
                                .background(Capsule().fill(Theme.accent))
                        }
                        Button { answer(false) } label: {
                            Text("Decline").scaledFont(17, weight: .semibold).foregroundStyle(Theme.primary)
                                .frame(maxWidth: .infinity).scaledPadding(.vertical, 14)
                                .background(Capsule().fill(Theme.pill))
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(working)
                    .scaledPadding(.top, 8)
                } else {
                    Button("Close", action: onClose).scaledFont(17, weight: .semibold).scaledPadding(.top, 8)
                }
            } else if let error = invite.error {
                Text(error == .notFound ? "This invitation does not exist" : "Could not open this invitation")
                    .scaledFont(22, weight: .bold).foregroundStyle(Theme.primary)
                ErrorBanner(error: error)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
            Spacer(minLength: 0)
        }
        .scaledPadding(.horizontal, 24)
        .scaledPadding(.top, 16)
        .background(Theme.background)
    }

    private func title(_ p: FriendInvitePreview) -> String {
        switch p.state {
        case .open: "\(p.name) invited you"
        case .friends: "You and \(p.name) are already friends"
        case .self: "This is your own invitation"
        case .expired: "This invitation has expired"
        case .used: "This invitation was already used"
        }
    }

    private func text(_ p: FriendInvitePreview) -> String {
        switch p.state {
        case .open: "Friends see each other's upcoming flights, nothing else. Either of you can stop sharing or end it at any time."
        case .friends: "Their flights are in your Friends tab."
        case .self: "Send it to a friend: whoever opens it first can accept."
        case .expired, .used: "Ask \(p.name) for a new link, or for their friend code."
        }
    }

    private func answer(_ accept: Bool) {
        working = true
        Task {
            failure = await onAnswer(accept)
            working = false
        }
    }
}
