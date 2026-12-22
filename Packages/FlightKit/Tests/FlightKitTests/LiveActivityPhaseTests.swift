import Foundation
import Testing
@testable import FlightKit

/// FL-32: what the animated Live Activity (Island A, Lock Screen A) shows in each phase of AF 84.
@Suite struct LiveActivityPhaseTests {
    typealias State = FlightActivityAttributes.ContentState

    /// AF 84 leaves CDG 13:10 Paris (12:10 UTC) and lands SFO 15:20 local (23:20 UTC).
    let out = Date(timeIntervalSince1970: 1_796_731_800)
    var inn: Date { out.addingTimeInterval(670 * 60) }
    func at(_ minutes: Double) -> Date { out.addingTimeInterval(minutes * 60) }

    var attributes: FlightActivityAttributes {
        FlightActivityAttributes(flightId: UUID(), ident: "AF84", originIata: "CDG", destinationIata: "SFO",
                                 scheduledOut: out, scheduledIn: inn,
                                 originTimeZone: "Europe/Paris", destinationTimeZone: "America/Los_Angeles")
    }

    func display(_ s: State, now minutes: Double) -> FlightActivityDisplay {
        FlightActivityDisplay(attributes, s, now: at(minutes))
    }

    @Test func taxiIsNotAirborne() {
        let d = display(State(status: .departed, estimatedOut: out, estimatedIn: inn), now: 10)
        #expect(!d.isAirborne)
        #expect(d.phase != .airborne)
        #expect(d.statusText == "Left the gate")
        #expect(d.ringFraction == 0)
    }

    @Test func atTheGate() {
        let d = display(State(status: .scheduled, gateOrigin: "K40", estimatedOut: out, estimatedIn: inn,
                              boardingAt: at(-40)), now: -160)
        #expect(d.phase == .scheduled)
        #expect(d.countdownTarget == out && d.countdownRuns)
        #expect(d.countdownLabel == "Departs in")
        #expect(d.countdownText == "2:40:00")
        #expect(d.phaseSymbol == "door.left.hand.open")
        #expect(d.compactLabel == "K40" && d.compactLabelIsGate)
        #expect(d.currentGate == "K40" && d.changedGate == nil)
        #expect(d.departureTime == "13:10" && d.arrivalTime == "15:20")
        #expect(d.nightMapSubtitle == "Departs 13:10, CDG to SFO")
        #expect(abs(d.ringFraction - (1 - 160.0 / 180)) < 0.0001)
    }

    @Test func noGateYetShowsTheDestination() {
        let d = display(State(status: .scheduled, estimatedOut: out, estimatedIn: inn), now: -30)
        #expect(d.compactLabel == "SFO" && !d.compactLabelIsGate)
        #expect(d.currentGate == nil)
        #expect(d.countdownText == "30:00")
    }

    @Test func aGateChangeNamesTheOldGate() {
        let d = display(State(status: .scheduled, gateOrigin: "K36", estimatedOut: out, estimatedIn: inn,
                              gateChangedFrom: "K40"), now: -150)
        #expect(d.changedGate == "K40" && d.currentGate == "K36")
        // A stale mark (same gate) or a mark in the air flashes nothing.
        #expect(display(State(status: .scheduled, gateOrigin: "K36", gateChangedFrom: "K36"), now: -150).changedGate == nil)
        #expect(display(State(status: .enRoute, gateOrigin: "K36", gateDestination: "G91", gateChangedFrom: "K40"),
                        now: 30).changedGate == nil)
    }

    @Test func boardingOnceItsTimeIsPast() {
        let s = State(status: .scheduled, gateOrigin: "K36", estimatedOut: at(25), estimatedIn: at(685), boardingAt: at(-15))
        #expect(display(s, now: -16).phase == .scheduled)
        let d = display(s, now: -10)
        #expect(d.phase == .boarding)
        #expect(d.countdownLabel == "Boarding, departs in")
        #expect(d.nightMapSubtitle == "Boarding, departs 13:35")
        // Past the departure time and still at the gate: the time, no running timer.
        let late = display(s, now: 30)
        #expect(!late.countdownRuns && late.countdownLabel == "Boarding" && late.countdownText == "13:35")
    }

    @Test func inTheAir() {
        let d = display(State(status: .enRoute, gateOrigin: "K36", gateDestination: "G91", estimatedOut: out,
                              estimatedIn: inn, progress: 0.3), now: 250)
        #expect(d.phase == .airborne)
        #expect(d.countdownTarget == inn)
        #expect(d.countdownLabel == "Arrives in" && d.countdownText == "7:00:00")
        #expect(d.phaseSymbol == "airplane")
        #expect(d.compactLabel == "SFO" && !d.compactLabelIsGate)
        #expect(d.currentGate == "G91")
        #expect(d.nightMapSubtitle == "to SFO, arrives 15:20")
        #expect(abs(d.ringFraction - 250.0 / 670) < 0.0001)
    }

    @Test func downWithGateAndBelt() {
        let d = display(State(status: .landed, gateDestination: "G91", estimatedOut: out, estimatedIn: inn, progress: 1,
                              belt: "12", phaseStartedAt: at(666)), now: 672)
        #expect(d.phase == .landed && !d.countdownRuns)
        #expect(d.countdownLabel == "Landed" && d.countdownText == "15:16")
        #expect(d.nightMapTitle == "Landed")
        #expect(d.nightMapSubtitle == "SFO, Gate G91, Belt 12")
        #expect(d.compactLabel == "G91" && d.phaseSymbol == "airplane.arrival")
        #expect(d.ringFraction == 1)
    }

    @Test func offThePlan() {
        let c = display(State(status: .canceled, gateOrigin: "K40", estimatedOut: out, estimatedIn: inn), now: -60)
        #expect(c.phase == .canceled && c.countdownTarget == nil && c.currentGate == nil)
        #expect(c.nightMapTitle == "Canceled" && c.nightMapSubtitle == "CDG to SFO")
        let v = display(State(status: .diverted, estimatedOut: out, estimatedIn: inn), now: 300)
        #expect(v.phase == .diverted && v.nightMapSubtitle == "Was going to SFO")
    }

    @Test func timerFormat() {
        #expect(FlightActivityDisplay.timer(2 * 3600 + 40 * 60) == "2:40:00")
        #expect(FlightActivityDisplay.timer(40 * 60 + 5.9) == "40:05")
        #expect(FlightActivityDisplay.timer(-3) == "0:00")
    }
}
