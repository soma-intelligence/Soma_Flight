import Foundation

/// The first photo of a past flight's journal, for the Passport tab.
public struct JournalCover: Sendable, Identifiable, Equatable {
    public var flight: PastFlight
    public var photo: JournalPhoto.ID
    /// The thumbnail's JPEG bytes.
    public var thumbnail: Data
    /// Photos the flight holds.
    public var count: Int
    public var id: PastFlight.ID { flight.id }
}

/// One journal photo at full size, for the year's passport.
public struct JournalPrint: Sendable, Equatable {
    public var flight: PastFlight
    public var photo: JournalPhoto.ID
    /// The stored copy's JPEG bytes.
    public var image: Data
}

/// What the Passport brings back on its own (owner, 2026-12-22: after the trip, the Passport is there to
/// remember).
enum PassportMemories {
    /// Days either side of today an anniversary still counts.
    static let reach = 3

    /// The flight whose anniversary is nearest to `now`'s day, `reach` days away at most, then the most recent.
    /// Never a canceled flight, nor one of the last eleven months: that trip is not a memory yet. A flight's
    /// day is the one at its departure airport, like its year.
    static func thisWeek(_ flights: [PastFlight], now: Date, zone: TimeZone) -> PastFlight? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let today = local.dateComponents([.year, .month, .day], from: now)
        guard let year = today.year, let day = utc.date(from: today) else { return nil }
        var zones: [String: TimeZone] = [:]

        func distance(_ f: PastFlight) -> Int? {
            let name = f.originTz ?? "UTC"
            let tz = zones[name] ?? TimeZone(identifier: name) ?? .gmt
            zones[name] = tz
            local.timeZone = tz
            var on = local.dateComponents([.month, .day], from: f.date)
            // Around New Year the nearest anniversary can fall in the year before or after.
            return [year - 1, year, year + 1].compactMap { y -> Int? in
                on.year = y
                return utc.date(from: on).map { abs(Int(($0.timeIntervalSince(day) / 86_400).rounded())) }
            }.min()
        }

        var best: (flight: PastFlight, days: Int)?
        for f in flights where f.status != .canceled && now.timeIntervalSince(f.date) > 335 * 86_400 {
            guard let days = distance(f), days <= reach else { continue }
            let wins = best.map { days != $0.days ? days < $0.days : f.date > $0.flight.date } ?? true
            if wins { best = (f, days) }
        }
        return best?.flight
    }

    /// "1 year ago this week". Whole years between the flight and the anniversary near `now`.
    static func ago(_ flight: PastFlight, now: Date) -> String {
        let years = max(1, Int((now.timeIntervalSince(flight.date) / (365.25 * 86_400)).rounded()))
        return years == 1 ? Format.words("1 year ago this week") : Format.words("\(years) years ago this week")
    }
}
