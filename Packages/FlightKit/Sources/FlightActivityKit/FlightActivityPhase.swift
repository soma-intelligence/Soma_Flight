import Foundation

/// Where the flight is for the animated Live Activity (FL-32): at the gate, boarding, in the air, down, or
/// off the plan.
public enum FlightActivityPhase: String, Sendable, Hashable {
    case scheduled, boarding, taxiing, airborne, landed, canceled, diverted

    /// Before take-off: the departure gate and the time to departure lead.
    public var isBeforeDeparture: Bool { self == .scheduled || self == .boarding }
}

public extension FlightActivityDisplay {
    /// The phase at `now`: boarding once `boardingAt` is past and the plane has not left.
    var phase: FlightActivityPhase {
        switch state.status {
        case .canceled: return .canceled
        case .diverted: return .diverted
        case .landed, .arrived: return .landed
        case .departed: return .taxiing
        case .enRoute: return .airborne
        case .scheduled, .unknown:
            if let boarding = state.boardingAt, (now ?? .now) >= boarding { return .boarding }
            return .scheduled
        }
    }

    /// What the countdown counts to: the departure before take-off, the arrival in the air, nothing after.
    var countdownTarget: Date? {
        switch phase {
        case .scheduled, .boarding: state.estimatedOut
        case .taxiing, .airborne: state.estimatedIn
        default: nil
        }
    }

    /// The countdown is running: a target still ahead of `now`.
    var countdownRuns: Bool { countdownTarget.map { $0 > (now ?? .now) } ?? false }

    /// The line over the big countdown: "Departs in", "Boarding, departs in", "Lands in", "Landed".
    var countdownLabel: String {
        switch phase {
        case .scheduled: countdownRuns ? "Departs in" : "Departing"
        case .boarding: countdownRuns ? "Boarding, departs in" : "Boarding"
        case .taxiing, .airborne: countdownRuns ? "Arrives in" : "Arriving"
        case .landed: state.status == .arrived ? "Arrived" : "Landed"
        case .canceled: "Canceled"
        case .diverted: "Diverted"
        }
    }

    /// The countdown as `Text(timerInterval:)` draws it at `now` ("2:40:00", "40:00"), for a frozen
    /// render (snapshots, previews) that must look like the device. Once the target is past, or with no
    /// countdown, the time that matters instead: the landing time once down, a status word otherwise.
    var countdownText: String {
        if let target = countdownTarget, countdownRuns {
            return Self.timer(target.timeIntervalSince(now ?? .now))
        }
        switch phase {
        case .landed: return Self.clock(state.phaseStartedAt ?? state.estimatedIn, destinationZone, twelveHour: twelveHour)
        case .scheduled, .boarding: return departureTime
        case .taxiing, .airborne: return arrivalTime
        case .canceled: return "Canceled"
        case .diverted: return "Diverted"
        }
    }

    /// "2:40:00" over an hour, "40:00" under, as the system timer writes it.
    static func timer(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// The SF Symbol for the phase: the gate door before take-off, the plane in the air, the arrival
    /// once down.
    var phaseSymbol: String {
        switch phase {
        case .scheduled, .boarding: "door.left.hand.open"
        case .taxiing: "airplane.departure"
        case .airborne: "airplane"
        case .landed: "airplane.arrival"
        case .canceled: "xmark"
        case .diverted: "arrow.triangle.branch"
        }
    }

    /// The gate that matters now: the departure gate before take-off, the arrival gate after.
    var currentGate: String? {
        switch phase {
        case .scheduled, .boarding: state.gateOrigin
        case .taxiing, .airborne, .landed: state.gateDestination
        case .canceled, .diverted: nil
        }
    }

    /// The old departure gate, while this update carries a gate change.
    var changedGate: String? {
        guard phase.isBeforeDeparture, let old = state.gateChangedFrom, old != state.gateOrigin else { return nil }
        return old
    }

    /// The compact island's leading word: the departure gate before take-off (the destination code while
    /// none is known), the destination in the air, the arrival gate once down.
    var compactLabel: String {
        switch phase {
        case .scheduled, .boarding: state.gateOrigin ?? attributes.destinationIata
        case .taxiing, .airborne: attributes.destinationIata
        case .landed: state.gateDestination ?? attributes.destinationIata
        case .canceled, .diverted: attributes.destinationIata
        }
    }

    /// The compact label is a departure gate (drawn gate yellow).
    var compactLabelIsGate: Bool { phase.isBeforeDeparture && state.gateOrigin != nil }

    /// How full the minimal ring is: before take-off the last three hours to departure fill it, in the
    /// air the progress, once down it is full.
    var ringFraction: Double {
        switch phase {
        case .scheduled, .boarding:
            guard let out = state.estimatedOut else { return 0 }
            let left = out.timeIntervalSince(now ?? .now)
            return min(1, max(0, 1 - left / Self.ringLead))
        case .airborne: return progress
        case .landed: return 1
        case .taxiing, .canceled, .diverted: return 0
        }
    }

    /// The window before departure the ring fills over.
    static let ringLead: TimeInterval = 3 * 3600

    /// The lock screen card's line under the countdown: "Departs 13:10, CDG to SFO", "Boarding, departs
    /// 13:10", "to SFO, lands 15:20", "SFO, Gate G91, Belt 12".
    var nightMapSubtitle: String {
        let origin = attributes.originIata, dest = attributes.destinationIata
        switch phase {
        case .scheduled: return String(localized: "Departs \(departureTime), \(origin) to \(dest)", bundle: .main)
        case .boarding: return String(localized: "Boarding, departs \(departureTime)", bundle: .main)
        case .taxiing: return UIText.localized("Left the gate")
        case .airborne: return String(localized: "to \(dest), arrives \(arrivalTime)", bundle: .main)
        case .landed:
            return [dest, state.gateDestination.map { "Gate \($0)" }, state.belt.map { "Belt \($0)" }]
                .compactMap { $0 }.joined(separator: ", ")
        case .canceled: return "\(origin) to \(dest)"
        case .diverted: return String(localized: "Was going to \(dest)", bundle: .main)
        }
    }

    /// The lock screen card's title: the countdown while it runs, else the phase word.
    var nightMapTitle: String {
        if countdownRuns { return countdownText }
        switch phase {
        case .landed, .canceled, .diverted: return countdownLabel
        default: return countdownText
        }
    }
}
