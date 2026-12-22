import Foundation
import SwiftUI
import Testing
@testable import FlightActivityKit
@testable import FlightKit

/// The owner's calls. 2026-11-18, after the premium audit: an airport direction reads Moderate from a 10 min
/// average or more than a quarter of its flights late. 2026-12-22, after the design review: a canceled flight
/// is red (it was grey), and a delay under 15 min is in the plain text colour (it was green).
@MainActor @Suite struct OwnerCallsTests {
    func perf(total: Int, delayed: Int, avg: Int) -> AirportPerformance {
        AirportPerformance(total: total, onTime: total - delayed, delayed: delayed, canceled: 0,
                           avgDelayMinutes: avg, trend: [])
    }

    @Test func moderateFromTenMinutesOrAQuarterLate() {
        #expect(perf(total: 100, delayed: 10, avg: 9).delayStats.severity == .normal)
        #expect(perf(total: 100, delayed: 10, avg: 10).delayStats.severity == .moderate)
        #expect(perf(total: 100, delayed: 25, avg: 5).delayStats.severity == .normal, "a quarter exactly stays Calm")
        #expect(perf(total: 100, delayed: 26, avg: 5).delayStats.severity == .moderate)
        // The seed's SFO: 11 min average and 53 of 156 late no longer read "Calm".
        #expect(PreviewData.stats("KSFO").severity == .moderate)
        #expect(AirportStatus.board(AirportBrief(total: 100, onTime: 90, delayed: 10, canceled: 0, avgDelayMinutes: 10),
                                    "Departures").level == .minor)
    }

    @Test func canceledIsRedEverywhere() {
        #expect(Theme.canceled == Theme.veryLate && Theme.canceledText == Theme.veryLateText)
        #expect(FlightStatusSummary.tone(for: .canceled) == Theme.canceled)
        #expect(FlightStatusSummary.textTone(for: .canceled) == Theme.canceledText)
        let f = PreviewData.canceled
        #expect(FriendFacts.when(f, now: PreviewData.now).color == Theme.canceledText)
        #expect(ActivityPalette.color(.canceled) == ActivityPalette.veryLate)
        let activity = FlightActivityDisplay(.from(f, lookup: { _ in nil }), .from(f, now: PreviewData.now))
        #expect(activity.statusColor == ActivityPalette.veryLate)
        // The airport charts keep their hatched grey: beside the red of the late flights, red would hide it.
        #expect(Theme.canceledHatch != Theme.canceled)
    }

    /// AF 84 in the air, landing `minutes` after schedule.
    func landing(_ minutes: Int) -> Flight {
        var f = PreviewData.enRoute
        f.actualIn = nil
        f.estimatedIn = f.scheduledIn?.addingTimeInterval(Double(minutes) * 60)
        return f
    }

    @Test func aSmallDelayIsNeutralEverywhere() {
        let now = PreviewData.now
        for m in [1, 11, 14] {
            let f = landing(m)
            #expect(f.level == .onTime, "still on time for the counts")
            let s = FlightStatusSummary.make(for: f, now: now)
            #expect(s.text == "\(m)m late")
            #expect(s.tone == Theme.primary && s.textTone == Theme.primary)
            #expect(FriendFacts.when(f, now: now).color == Theme.primary)
            let hero = HeroFacts.make(f, airline: nil, origin: nil, planned: nil, actual: nil, prediction: nil,
                                      unit: .km, clock: .h24, now: now)
            #expect(hero.tone == Theme.primary && hero.textTone == Theme.primary)
            #expect(FlightWidgetDisplay.tone(m) == .neutral)
        }
        // On time and early stay green, 15 min and more keep their amber and red.
        for (m, color) in [(0, Theme.onTimeText), (-4, Theme.onTimeText), (15, Theme.lateText), (45, Theme.veryLateText)] {
            #expect(FlightStatusSummary.make(for: landing(m), now: now).textTone == color, "\(m) min")
        }
        #expect(FlightWidgetDisplay.tone(0) == .onTime && FlightWidgetDisplay.tone(15) == .late)
    }

    /// Each time takes the colour of its own delay: left 25 min late and landing 11 min late is amber then plain.
    @Test func eachTimeSpeaksOfItsOwnDelay() {
        #expect(DetailFacts.offsetTone(nil) == Theme.primary)
        #expect(DetailFacts.offsetTone(-3) == Theme.onTimeText)
        #expect(DetailFacts.offsetTone(0) == Theme.onTimeText)
        #expect(DetailFacts.offsetTone(11) == Theme.primary)
        #expect(DetailFacts.offsetTone(25) == Theme.lateText)
        #expect(DetailFacts.offsetTone(50) == Theme.veryLateText)
        let scheduled = PreviewData.now
        func row(_ m: Double) -> Color? {
            MyFlightRow.timeTone(PreviewData.enRoute, time: scheduled.addingTimeInterval(m * 60), scheduled: scheduled)
        }
        #expect(row(0) == nil && row(-5) == nil && row(11) == nil)
        #expect(row(25) == Theme.lateText && row(50) == Theme.veryLateText)
        #expect(MyFlightRow.timeTone(PreviewData.canceled, time: scheduled, scheduled: scheduled) == Theme.secondary)
    }
}
