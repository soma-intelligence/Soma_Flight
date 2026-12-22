import SwiftUI

/// The refined status line of a flight (R1, R3, R9): the words, the delay level that colours them, and the
/// trip's progress while the flight is in the air. Pure: the same flight, clock and airports always give the
/// same summary, so the rows, the hero card and the tests agree.
///
/// Named `FlightStatusSummary` because `FlightStatus` is already the provider's status enum.
///
/// The level comes from the delay the words name, through `DelayLevel.for(delay:status:)` (on time under
/// 15 min, late 15 to 44, very late 45 or more), so the colour and the words always speak of the same delay.
public struct FlightStatusSummary: Hashable, Sendable {
    /// "11m late", "On time · gate B22", "Canceled", "Diverted to OAK". The times stand beside it on every
    /// screen, so it never repeats them. Built from format keys in the app's catalog ("%@ late", "gate %@"),
    /// so it reads in the user's language; the pieces are joined with " · " (A1).
    public var text: String
    /// The delay level behind the colour.
    public var level: DelayLevel
    /// Fraction of the trip flown, 0...1, while departed or en route; nil otherwise.
    public var progress: Double?
    /// The text ends with the scheduled arrival ("Scheduled arrival 05:17"): in the air with no estimate.
    public var showsLandingTime: Bool
    /// The words name a delay of 1 to 14 min: on time by its level, but in the plain text colour.
    public var isSlightlyLate: Bool

    public init(text: String, level: DelayLevel, progress: Double? = nil, showsLandingTime: Bool = false,
                isSlightlyLate: Bool = false) {
        self.text = text; self.level = level; self.progress = progress; self.showsLandingTime = showsLandingTime
        self.isSlightlyLate = isSlightlyLate
    }

    /// A line that names `delay`: its level and whether it is slight both come from it.
    private init(text: String, naming delay: Duration?, status: FlightStatus, progress: Double? = nil,
                 showsLandingTime: Bool = false) {
        self.init(text: text, level: DelayLevel.for(delay: delay, status: status), progress: progress,
                  showsLandingTime: showsLandingTime, isSlightlyLate: DelayLevel.isSlight(delay))
    }

    /// The colour of the dot and the progress bar: plain for a slight delay, else the level's.
    public var tone: Color { isSlightlyLate ? Theme.primary : Self.tone(for: level) }

    /// The colour of the words: the same hue as `tone`, darkened in light mode to reach 4.5:1 (A3).
    public var textTone: Color { isSlightlyLate ? Theme.primary : Self.textTone(for: level) }

    /// The status line's colour for `level`: the delay colour, red for canceled (owner call 2026-12-22).
    public static func tone(for level: DelayLevel) -> Color { level.color }

    /// `tone(for:)` as a text colour (`DelayLevel.textColor`, `Theme.canceledText` for canceled).
    public static func textTone(for level: DelayLevel) -> Color { level.textColor }

    /// The separator between the pieces of a status line.
    static let separator = " \u{00B7} "

    private static func words(_ value: String.LocalizationValue) -> String {
        String(localized: value, bundle: .main)
    }

    private static func joined(_ pieces: String?...) -> String {
        pieces.compactMap { $0 }.joined(separator: separator)
    }

    /// The summary of `flight` at `now`.
    /// - Parameters:
    ///   - origin: the departure airport, for the local departure time.
    ///   - destination: where the flight actually goes (the diversion airport once diverted), for the local
    ///     arrival time and "Diverted to OAK".
    ///   - clock: the user's clock style (`Units.clock`).
    public static func make(for flight: Flight, now: Date, origin: Airport? = nil, destination: Airport? = nil,
                            clock: TimeStyle = .h24) -> FlightStatusSummary {
        switch flight.status {
        case .canceled:
            return .init(text: words("Canceled"), level: .canceled)

        case .diverted:
            guard let d = destination, d.id != flight.destinationIcao else {
                return .init(text: words("Diverted"), level: .diverted)
            }
            let code = d.iata ?? d.id
            return .init(text: words("Diverted to \(code)"), level: .diverted)

        case .landed, .arrived:
            let atGate = flight.status == .arrived || flight.actualIn != nil
            guard let delay = flight.arrivalDelay else {
                return .init(text: atGate ? words("Arrived") : words("Landed"), level: .onTime)
            }
            let m = Format.minutes(delay)
            let text: String
            if m >= 1 {
                let span = Format.minutes(m)
                text = atGate ? words("Arrived \(span) late") : words("Landed \(span) late")
            } else if m <= -1 {
                let span = Format.minutes(-m)
                text = atGate ? words("Arrived \(span) early") : words("Landed \(span) early")
            } else {
                text = atGate ? words("Arrived on time") : words("Landed on time")
            }
            return .init(text: text, naming: delay, status: flight.status)

        case .departed, .enRoute:
            let taxi = flight.status == .departed ? words("Left the gate") : nil
            let posted = flight.actualIn ?? flight.estimatedIn
            // Without an estimate the line says the time is only the schedule.
            let arrival = posted != nil ? nil : flight.scheduledIn.map { date -> String in
                let time = Format.airportClock(date, destination, clock)
                return words("Scheduled arrival \(time)")
            }
            let delay = posted.flatMap { eta in flight.scheduledIn.map { Duration.seconds(eta.timeIntervalSince($0)) } }
            let change = delay.map { value -> String in
                let minutes = Format.minutes(value)
                if minutes == 0 { return words("On time") }
                let span = Format.minutes(abs(minutes))
                return minutes > 0 ? words("\(span) late") : words("\(span) early")
            }
            let text = joined(taxi, change, arrival)
            return .init(text: text.isEmpty ? words("In the air") : text,
                         naming: delay, status: flight.status,
                         progress: flight.progress(at: now), showsLandingTime: arrival != nil)

        case .scheduled, .unknown:
            let gate = flight.gateOrigin.flatMap { g -> String? in g.isEmpty ? nil : words("gate \(g)") }
            guard let dep = flight.departureDelay else {
                // Only the schedule is known: say so rather than promise "On time".
                return .init(text: joined(words("Scheduled"), gate), level: .onTime)
            }
            let m = Format.minutes(dep)
            guard m >= 1 else { return .init(text: joined(words("On time"), gate), level: .onTime) }
            let span = Format.minutes(m)
            return .init(text: joined(words("\(span) late"), gate),
                         naming: dep, status: flight.status)
        }
    }
}
