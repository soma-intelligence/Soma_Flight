import Foundation
import Testing
@testable import FlightKit

/// A forecast is never worded as a fact: "Heavy delays today" needs delays counted at the airport, and a
/// predicted delay never wears the green of "on time". Seen in the store pictures of 2026-12-23: Oslo with 93%
/// of its departures on time under "Heavy delays today", DY 608 "Likely 20 min late" in green.
@MainActor @Suite struct ForecastWordsTests {
    static let now = Date(timeIntervalSince1970: 1_798_096_560)

    static func stats(total: Int, late: Int, avg: Double, severity: Severity) -> DelayStats {
        DelayStats(total: total, onTime: total - late, delayed15: late, canceled: 0, avgDelayMinutes: avg, perHour: [],
                   worstRoutes: [], worstAirlines: [], severity: severity)
    }

    /// Oslo, 2026-12-24 08:16: one departure in 15 held up, one arrival in 10 hours late.
    static let oslo = (departures: stats(total: 15, late: 1, avg: 6, severity: .normal),
                       arrivals: stats(total: 10, late: 1, avg: 48, severity: .major))
    static let calm = stats(total: 100, late: 5, avg: 3, severity: .normal)

    static func forecast(_ level: AirportStatusLevel) -> [AdvisoryRowData] {
        let a = AirportAssessment(level: level, summary: "Very low clouds in the forecast", reasons: [
            .init(source: .forecast, level: level, text: "Very low clouds in the forecast", startsAt: now),
        ])
        let p = AirportPrograms(airportIcao: "ENGM", iata: "OSL", fetchedAt: now, programs: [], assessment: a,
                                hasFeed: false)
        return FAAFacts.airportRows(programs: p, notams: nil, code: "OSL", timeZone: .gmt, clock: .h24, now: now)
    }

    // MARK: The airport's card

    @Test func aForecastAloneSaysWhatIsLikely() {
        #expect(FAAFacts.issuesTitle(.major, programs: Self.forecast(.major)) == "Disruption likely")
        #expect(FAAFacts.issuesTitle(.moderate, programs: Self.forecast(.minor)) == "Possible slowdowns")
    }

    @Test func oneVeryLateFlightIsNotADayOfHeavyDelays() {
        #expect(FAAFacts.issuesSeverity(stats: Self.oslo, rows: []) == .moderate)
        let heavy = Self.stats(total: 40, late: 30, avg: 50, severity: .major)
        #expect(FAAFacts.issuesSeverity(stats: (heavy, Self.calm), rows: []) == .major)
        let line = AirportStatus.board(AirportBrief(total: 10, onTime: 9, delayed: 1, canceled: 0, avgDelayMinutes: 48),
                                       "Arrivals")
        #expect(line.level == .minor)
    }

    /// The whole card of that morning: red by its forecast, titled by it, and the forecast row does not repeat
    /// the title.
    @Test func osloThatMorning() {
        let rows = Self.forecast(.major), stats = [Self.oslo.departures, Self.oslo.arrivals]
        let level = FAAFacts.issuesSeverity(stats: Self.oslo, rows: rows)
        #expect(level == .major)
        let title = FAAFacts.issuesTitle(level, stats: stats, programs: rows)
        #expect(title == "Disruption likely")
        let causes = AirportSeverityFacts.causes(departures: stats[0], arrivals: stats[1], weather: nil, programs: rows,
                                                 under: title)
        #expect(causes.map(\.title) == ["Forecast", "Departures", "Arrivals"])
        // Without the forecast: one very late arrival.
        #expect(FAAFacts.issuesTitle(.moderate, stats: stats, programs: []) == "Some delays")
        // Late for real: the title says so, whatever the forecast.
        let heavy = Self.stats(total: 40, late: 30, avg: 50, severity: .major)
        #expect(FAAFacts.issuesTitle(.major, stats: [heavy, Self.calm], programs: rows) == "Heavy delays today")
    }

    // MARK: The airport's status line

    @Test func theStatusTitleKeepsAForecastAForecast() {
        let a = AirportAssessment(level: .major, summary: "Very low clouds in the forecast")
        #expect(AirportStatusTitle.of(AirportStatus.of(nil, assessment: a)) == "Disruption likely")
        let b = AirportAssessment(level: .minor, summary: "Snow in the forecast")
        #expect(AirportStatusTitle.of(AirportStatus.of(nil, assessment: b)) == "Possible slowdowns")
        // Delays counted at the same level make it a fact.
        let bad = AirportBrief(total: 100, onTime: 40, delayed: 60, canceled: 0, avgDelayMinutes: 50)
        #expect(AirportStatusTitle.of(AirportStatus.of(nil, live: .init(icao: "X", departures: bad, arrivals: nil),
                                                       assessment: a)) == "Major disruption")
    }

    // MARK: The flight's hero

    private func hero(_ confidence: DelayPrediction.Confidence?, estimatedOut: Date? = nil) -> HeroFacts {
        var f = DetailHeroTests.af84
        f.estimatedOut = estimatedOut
        let p = confidence.map {
            DelayPrediction(minutes: 20, reason: .originWeather, confidence: $0, reasonTitle: "Weather at OSL",
                            summary: "Likely 20 min late: weather at OSL")
        }
        return HeroFacts.make(f, airline: nil, origin: DetailHeroTests.cdg, planned: DetailHeroTests.sfo,
                              actual: DetailHeroTests.sfo, prediction: p, unit: .km, clock: .h24,
                              now: f.scheduledOut!.addingTimeInterval(-3 * 3600))
    }

    @Test func aPredictedDelayIsNeverGreen() {
        let likely = hero(.medium)
        #expect(likely.headline == "Likely 20 min late")
        #expect(likely.note == "Predicted. Weather at OSL. Medium confidence.")
        #expect(likely.tone == Theme.late && likely.textTone == Theme.lateText)
        let unsure = hero(.low)
        #expect(unsure.tone == Theme.primary && unsure.textTone == Theme.primary)
        // No prediction, or the airline's own moved time: the official status keeps its colour.
        #expect(hero(nil).textTone == Theme.onTimeText)
        let moved = hero(.medium, estimatedOut: DetailHeroTests.af84.scheduledOut!.addingTimeInterval(50 * 60))
        #expect(moved.textTone == Theme.veryLateText)
    }
}
