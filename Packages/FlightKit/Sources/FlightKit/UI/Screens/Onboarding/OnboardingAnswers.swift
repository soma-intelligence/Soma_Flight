import Foundation
import Observation

/// The answers of the first-run onboarding (FL-32), kept on the device in the app's defaults, next to the
/// units and the favourite airports. Once someone is signed in, `OnboardingApply` hands them to the places
/// they belong: the profile (first name), the alert preferences, the favourite airports and My Flights.
@MainActor @Observable
public final class OnboardingAnswers {
    public enum Frequency: String, Codable, CaseIterable, Sendable {
        case fewTimesAYear, everyMonth, everyWeek, mostDays

        /// Flights a year, the small win of the first question (reused on the plan).
        public var flightsAYear: Int {
            switch self {
            case .fewTimesAYear: 6
            case .everyMonth: 24
            case .everyWeek: 100
            case .mostDays: 250
            }
        }
    }

    public enum Follows: String, Codable, CaseIterable, Sendable { case trips, family, spotting, work }
    public enum Seat: String, Codable, CaseIterable, Sendable { case window, aisle, middle, any }
    public enum Alert: String, Codable, CaseIterable, Sendable { case gates, delays, boarding, landing }

    /// The favourite aircraft offered, in the mockup's order.
    public static let aircraft = ["A350", "787", "A380", "777", "737", "A320"]

    /// What is saved: everything the screens ask, and where the flow stands.
    struct Stored: Codable, Equatable {
        var frequency: Frequency?
        var homeAirport: String?
        var followed = false
        var firstName = ""
        var follows: [Follows] = []
        var seat: Seat?
        var favourites: [String] = []
        var alerts: [Alert] = []
        var signedAt: Date?
        var proDismissed = false
        var completed = false
        var applied = false
    }

    public var frequency: Frequency? { didSet { save() } }
    /// ICAO code of the home airport.
    public var homeAirport: String? { didSet { save() } }
    /// AF 84 was followed on the first live flight screen.
    public var followed = false { didSet { save() } }
    public var firstName = "" { didSet { save() } }
    public var follows: Set<Follows> = [] { didSet { save() } }
    public var seat: Seat? { didSet { save() } }
    public var favourites: Set<String> = [] { didSet { save() } }
    public var alerts: Set<Alert> = [] { didSet { save() } }
    public var signedAt: Date? { didSet { save() } }
    /// Not Now on the paywall: it is not shown again during the onboarding.
    public var proDismissed = false { didSet { save() } }
    /// The flow reached the app (or the user chose Sign In on the entry): it never shows again.
    public var completed = false { didSet { save() } }
    /// The answers reached the account (profile, alerts, favourites, the followed flight).
    public var applied = false { didSet { save() } }

    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var loading = false
    static let key = "onboarding.v2"

    /// - Parameter defaults: nil keeps the answers in memory (tests, previews, screenshot runs).
    public init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        guard let data = defaults?.data(forKey: Self.key),
              let s = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        loading = true
        frequency = s.frequency; homeAirport = s.homeAirport; followed = s.followed; firstName = s.firstName
        follows = Set(s.follows); seat = s.seat; favourites = Set(s.favourites); alerts = Set(s.alerts)
        signedAt = s.signedAt; proDismissed = s.proDismissed; completed = s.completed; applied = s.applied
        loading = false
    }

    var stored: Stored {
        Stored(frequency: frequency, homeAirport: homeAirport, followed: followed, firstName: firstName,
               follows: Follows.allCases.filter(follows.contains), seat: seat,
               favourites: Self.aircraft.filter(favourites.contains), alerts: Alert.allCases.filter(alerts.contains),
               signedAt: signedAt, proDismissed: proDismissed, completed: completed, applied: applied)
    }

    private func save() {
        guard !loading, let defaults, let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// The first name as typed, trimmed, with a capital first letter ("quentin" reads "Quentin").
    public var name: String {
        let t = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = t.first else { return "" }
        return first.uppercased() + t.dropFirst()
    }

    /// How many answers the plan was built from: one per question answered, one per pick in a multi.
    public var answerCount: Int {
        (name.isEmpty ? 0 : 1) + (frequency == nil ? 0 : 1) + (homeAirport == nil ? 0 : 1) + (followed ? 1 : 0)
            + follows.count + (seat == nil ? 0 : 1) + favourites.count + alerts.count
    }

    /// Flights the free plan would count from what the user follows: their own trip, plus family (two) and
    /// work (one), at most the free plan's 3 (the paywall's meter).
    public var freeFlightsUsed: Int {
        min(3, 1 + (follows.contains(.family) ? 2 : 0) + (follows.contains(.work) ? 1 : 0))
    }

    /// The P.S. of the founder's note: the first answer that has something to say, else an open door.
    /// Pure on the answers, so tests pin the order (favourite A350, window, family, aisle, else).
    public var postscript: String {
        if favourites.contains("A350") { return "AF 84 is an A350 today. You picked a good first one." }
        if seat == .window { return "Window seat, noted. Before each flight I'll show you which side gets the sun." }
        if follows.contains(.family) { return "When family flies, their plane shows up in teal on your globe." }
        if seat == .aisle { return "Aisle, noted. You'll hear about boarding before the line forms." }
        return "Write back anytime, even one line."
    }

    #if DEBUG
    /// The answers of a screenshot run that opens the flow on a later step.
    func sample() {
        frequency = .everyMonth; homeAirport = "KSFO"; followed = true; firstName = "Alex"
        follows = [.trips, .family]; seat = .window; favourites = ["A350"]; alerts = [.gates, .landing]
    }
    #endif

    /// Starts over (Debug's `-welcome reset`, tests).
    public func reset() {
        frequency = nil; homeAirport = nil; followed = false; firstName = ""; follows = []; seat = nil
        favourites = []; alerts = []; signedAt = nil; proDismissed = false; completed = false; applied = false
    }
}

public extension NotificationPreferences {
    /// The alert categories turned on from the onboarding's "Tell me when": each pick turns its own
    /// categories on, and the ones not picked off. Categories the question does not ask about stay as they are.
    func applying(_ alerts: Set<OnboardingAnswers.Alert>) -> NotificationPreferences {
        var p = self
        p.gates = alerts.contains(.gates)
        p.delays = alerts.contains(.delays)
        p.boarding = alerts.contains(.boarding)
        p.takeoffLanding = alerts.contains(.landing)
        return p
    }
}
