import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

/// The Live Activity of one followed flight. Shared by the app (which starts and updates it) and the
/// widget extension (which draws it).
///
/// The static part is set once, at start. Besides the ident and the two codes it keeps the flight id
/// (to find the activity of a flight again after a relaunch), the account it was started for (another
/// account, or nobody, ends it), the scheduled times (the content state
/// only has the best times, and the delay colour needs both) and the two airports' time zones (times
/// show in local time, as everywhere in the app).
public struct FlightActivityAttributes: Codable, Hashable, Sendable {
    public var flightId: UUID
    /// The signed-in user it was started for; nil when the app runs without accounts (fakes).
    public var ownerId: UUID?
    public var ident: String
    public var originIata: String
    public var destinationIata: String
    public var scheduledOut: Date?
    public var scheduledIn: Date?
    /// IANA identifiers; nil shows the device's zone.
    public var originTimeZone: String?
    public var destinationTimeZone: String?

    public init(flightId: UUID, ownerId: UUID? = nil, ident: String, originIata: String, destinationIata: String,
                scheduledOut: Date? = nil, scheduledIn: Date? = nil,
                originTimeZone: String? = nil, destinationTimeZone: String? = nil) {
        self.flightId = flightId; self.ownerId = ownerId; self.ident = ident
        self.originIata = originIata; self.destinationIata = destinationIata
        self.scheduledOut = scheduledOut; self.scheduledIn = scheduledIn
        self.originTimeZone = originTimeZone; self.destinationTimeZone = destinationTimeZone
    }

    /// What changes during the flight. The keys and value formats are the backend's `content-state`
    /// (push-sender): `status` is the flights table's string, `estimatedOut` and `estimatedIn` are ISO 8601
    /// strings (best estimate, else schedule) or null, `progress` is 0...1.
    ///
    /// FL-32 added four optional keys, all null when unknown: `boardingAt` (ISO 8601, when boarding opens),
    /// `gateChangedFrom` (the departure gate before a change, set for the one update that carries the
    /// change, so the card can flash it), `belt` (the baggage belt once down) and `phaseStartedAt` (ISO
    /// 8601, when the current phase began: take-off in the air, touchdown once down). An older state
    /// without them decodes with nil.
    ///
    /// ActivityKit decodes a pushed state with its own decoder, whose date strategy is not ISO 8601, so
    /// the dates are read and written as strings here. The app's own updates encode the same strings, so
    /// a state started by the app and one pushed by the backend decode alike.
    public struct ContentState: Codable, Hashable, Sendable {
        public var status: FlightStatus
        public var gateOrigin: String?
        public var gateDestination: String?
        public var estimatedOut: Date?
        public var estimatedIn: Date?
        public var progress: Double
        /// When boarding opens; nil when no one knows.
        public var boardingAt: Date?
        /// The departure gate before the change this update carries; nil on every other update.
        public var gateChangedFrom: String?
        /// The baggage belt at the arrival.
        public var belt: String?
        /// When the current phase began: take-off in the air, touchdown once down.
        public var phaseStartedAt: Date?

        public init(status: FlightStatus, gateOrigin: String? = nil, gateDestination: String? = nil,
                    estimatedOut: Date? = nil, estimatedIn: Date? = nil, progress: Double = 0,
                    boardingAt: Date? = nil, gateChangedFrom: String? = nil, belt: String? = nil,
                    phaseStartedAt: Date? = nil) {
            self.status = status; self.gateOrigin = gateOrigin; self.gateDestination = gateDestination
            self.estimatedOut = estimatedOut; self.estimatedIn = estimatedIn
            self.progress = Self.clamp(progress)
            self.boardingAt = boardingAt; self.gateChangedFrom = gateChangedFrom; self.belt = belt
            self.phaseStartedAt = phaseStartedAt
        }

        enum CodingKeys: String, CodingKey {
            case status, gateOrigin, gateDestination, estimatedOut, estimatedIn, progress
            case boardingAt, gateChangedFrom, belt, phaseStartedAt
        }

        /// Never fails on a value it does not know: an unknown or missing status is `.unknown`, an
        /// unreadable date is nil, a missing progress is 0. A failed decode would drop the whole update.
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let raw = try? c.decodeIfPresent(String.self, forKey: .status)
            status = raw.flatMap(FlightStatus.init(rawValue:)) ?? .unknown
            gateOrigin = try? c.decodeIfPresent(String.self, forKey: .gateOrigin)
            gateDestination = try? c.decodeIfPresent(String.self, forKey: .gateDestination)
            estimatedOut = Self.date(c, .estimatedOut)
            estimatedIn = Self.date(c, .estimatedIn)
            progress = Self.clamp((try? c.decodeIfPresent(Double.self, forKey: .progress)) ?? 0)
            boardingAt = Self.date(c, .boardingAt)
            gateChangedFrom = try? c.decodeIfPresent(String.self, forKey: .gateChangedFrom)
            belt = try? c.decodeIfPresent(String.self, forKey: .belt)
            phaseStartedAt = Self.date(c, .phaseStartedAt)
        }

        /// Every key is written, null included, as the backend sends them.
        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(status.rawValue, forKey: .status)
            try c.encode(gateOrigin, forKey: .gateOrigin)
            try c.encode(gateDestination, forKey: .gateDestination)
            try c.encode(estimatedOut.map(ISODate.string), forKey: .estimatedOut)
            try c.encode(estimatedIn.map(ISODate.string), forKey: .estimatedIn)
            try c.encode(progress, forKey: .progress)
            try c.encode(boardingAt.map(ISODate.string), forKey: .boardingAt)
            try c.encode(gateChangedFrom, forKey: .gateChangedFrom)
            try c.encode(belt, forKey: .belt)
            try c.encode(phaseStartedAt.map(ISODate.string), forKey: .phaseStartedAt)
        }

        private static func date(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Date? {
            guard let s = try? c.decodeIfPresent(String.self, forKey: key) else { return nil }
            return ISODate.parse(s)
        }

        private static func clamp(_ p: Double) -> Double { p.isFinite ? min(1, max(0, p)) : 0 }

        /// The flight is over for the activity: the backend ends it on these too.
        public var isFinal: Bool { status == .arrived || status == .canceled }

        /// The latest the card can stay current: an hour after the expected arrival.
        public var staleDate: Date? { estimatedIn?.addingTimeInterval(3600) }

        /// How long a card for a flight that is moving (in the air, or leaving within `soonWindow`) stays
        /// current without news. The backend pushes every few minutes then, so silence this long means the
        /// pushes stopped and the card must say so (E14).
        public static let liveStaleAfter: TimeInterval = 20 * 60
        /// Before departure, the window in which gate and delay news comes often.
        public static let soonWindow: TimeInterval = 3 * 3600

        /// When the system marks the card outdated (`context.isStale`), for an update sent or applied at
        /// `now`: `liveStaleAfter` later while the flight is moving, else `staleDate`. Never later than
        /// `staleDate`.
        public func staleDate(now: Date) -> Date? {
            let moving = status == .departed || status == .enRoute
                || ((status == .scheduled || status == .unknown)
                    && (estimatedOut.map { $0.timeIntervalSince(now) <= Self.soonWindow } ?? false))
            guard moving, !isFinal else { return staleDate }
            let soon = now.addingTimeInterval(Self.liveStaleAfter)
            guard let latest = staleDate else { return soon }
            return min(soon, latest)
        }

        /// Same card on screen: equal but for date noise under a second (the ISO round trip keeps
        /// milliseconds) and progress moves under 0.01. Saves updates that would change nothing. A gate
        /// change mark counts, so the update after the change clears it.
        public func looksLike(_ other: Self) -> Bool {
            func near(_ a: Date?, _ b: Date?) -> Bool {
                switch (a, b) {
                case (nil, nil): true
                case let (x?, y?): abs(x.timeIntervalSince(y)) < 1
                default: false
                }
            }
            return status == other.status && gateOrigin == other.gateOrigin && gateDestination == other.gateDestination
                && near(estimatedOut, other.estimatedOut) && near(estimatedIn, other.estimatedIn)
                && abs(progress - other.progress) < 0.01
                && near(boardingAt, other.boardingAt) && gateChangedFrom == other.gateChangedFrom
                && belt == other.belt && near(phaseStartedAt, other.phaseStartedAt)
        }
    }
}

#if canImport(ActivityKit) && os(iOS)
extension FlightActivityAttributes: ActivityAttributes {}
#endif

/// ISO 8601 as the backend writes it (`2026-10-29T14:05:00+00:00`, `...05:00.123456Z`).
public enum ISODate {
    private static let style = Date.ISO8601FormatStyle()
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// With or without fractional seconds (any number of digits), `Z` or a numeric offset, `T` or a
    /// space between date and time. Nil when it is not a date.
    public static func parse(_ raw: String) -> Date? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.count > 10, s[s.index(s.startIndex, offsetBy: 10)] == " " {
            s.replace(at: 10, with: "T")
        }
        // The format style reads the seconds' fraction inconsistently, so it is cut out and added back.
        var fraction = 0.0
        if let t = s.firstIndex(of: "T"), let dot = s[t...].firstIndex(of: ".") {
            let digits = s[s.index(after: dot)...].prefix(while: \.isNumber)
            guard !digits.isEmpty else { return nil }
            fraction = Double("0." + digits) ?? 0
            s.removeSubrange(dot..<s.index(dot, offsetBy: digits.count + 1))
        }
        guard let base = try? style.parse(s) else { return nil }
        return base.addingTimeInterval(fraction)
    }

    /// UTC, `Z`; fractional seconds (milliseconds) only when the date has some.
    public static func string(_ date: Date) -> String {
        let t = date.timeIntervalSince1970
        return t.rounded(.down) == t ? date.formatted(style) : date.formatted(fractional)
    }
}

private extension String {
    mutating func replace(at offset: Int, with c: Character) {
        let i = index(startIndex, offsetBy: offset)
        replaceSubrange(i...i, with: String(c))
    }
}
