#if os(macOS)
import AppKit
import SnapshotTesting
import SwiftUI
import Testing
@testable import FlightKit

/// Image snapshots of the animated Live Activity and widget (FL-32): Island A "Arc" (compact, minimal,
/// expanded), Lock Screen A "Night map" and Widget A "Ring", AF 84 in each phase of the approved mockup
/// (motion-onboarding/flight). Asserted against `__Snapshots__/LiveActivityArcSnapshotTests/`.
///
/// The clock is frozen (`activityFrozenClock`), so the countdowns draw as the system timer would at that
/// moment, and animations are off: each image is the state at rest after the motion. To record again:
///
///     SNAPSHOT_TESTING_RECORD=all swift test --package-path Packages/FlightKit --filter LiveActivityArcSnapshotTests
@MainActor
@Suite(.serialized)
struct LiveActivityArcSnapshotTests {
    typealias State = FlightActivityAttributes.ContentState

    /// AF 84 leaves CDG 13:10 Paris (12:10 UTC, 2026-12-08) and lands SFO 15:20 local.
    nonisolated static let out = Date(timeIntervalSince1970: 1_796_731_800)
    nonisolated static let inn = out.addingTimeInterval(670 * 60)
    nonisolated static func at(_ minutes: Double) -> Date { out.addingTimeInterval(minutes * 60) }

    nonisolated static let attributes = FlightActivityAttributes(
        flightId: UUID(uuidString: "6A1F7C2E-0000-4000-8000-000000000084")!, ident: "AF84",
        originIata: "CDG", destinationIata: "SFO", scheduledOut: out, scheduledIn: inn,
        originTimeZone: "Europe/Paris", destinationTimeZone: "America/Los_Angeles")

    /// The mockup's events, each at its own moment (minutes from departure).
    nonisolated static let phases: [(String, FlightActivityDisplay)] = {
        func d(_ s: State, _ now: Double, stale: Bool = false) -> FlightActivityDisplay {
            FlightActivityDisplay(attributes, s, now: at(now), isStale: stale)
        }
        return [
            ("gate", d(State(status: .scheduled, gateOrigin: "K40", estimatedOut: out, estimatedIn: inn,
                             boardingAt: at(-40)), -160)),
            ("gateChange", d(State(status: .scheduled, gateOrigin: "K36", estimatedOut: out, estimatedIn: inn,
                                   boardingAt: at(-40), gateChangedFrom: "K40"), -158)),
            ("late", d(State(status: .scheduled, gateOrigin: "K36", estimatedOut: at(25), estimatedIn: at(685),
                             boardingAt: at(-15)), -120)),
            ("boarding", d(State(status: .scheduled, gateOrigin: "K36", estimatedOut: at(25), estimatedIn: at(685),
                                 boardingAt: at(-15)), -10)),
            ("air", d(State(status: .enRoute, gateOrigin: "K36", gateDestination: "G91", estimatedOut: at(25),
                            estimatedIn: at(685), progress: 0.37, phaseStartedAt: at(37)), 270)),
            ("airStale", d(State(status: .enRoute, gateOrigin: "K36", gateDestination: "G91", estimatedOut: at(25),
                                 estimatedIn: at(685), progress: 0.37, phaseStartedAt: at(37)), 290, stale: true)),
            ("landed", d(State(status: .landed, gateOrigin: "K36", gateDestination: "G91", estimatedOut: at(25),
                               estimatedIn: at(681), progress: 1, belt: "12", phaseStartedAt: at(676)), 686)),
            ("canceled", d(State(status: .canceled, gateOrigin: "K40", estimatedOut: out, estimatedIn: inn), -100)),
        ]
    }()

    nonisolated static func widgetFlight(_ status: FlightStatus, gate: String? = "K40") -> WidgetFlight {
        WidgetFlight(id: attributes.flightId, ident: "AF84", airlineIcao: "AFR",
                     origin: WidgetAirport(code: "CDG", city: "Paris", timeZone: "Europe/Paris"),
                     destination: WidgetAirport(code: "SFO", city: "San Francisco", timeZone: "America/Los_Angeles"),
                     scheduledOut: out, scheduledIn: inn, bestOut: out, bestIn: inn, status: status,
                     gateOrigin: gate, gateDestination: "G91", departureDelayMinutes: 0, arrivalDelayMinutes: 0)
    }

    /// Draws `content` on a grey page, dark, at 3x, and compares it with the reference `name`.
    func assertImage<V: View>(_ content: V, named name: String, width: CGFloat,
                              fileID: StaticString = #fileID, file: StaticString = #filePath,
                              testName: String = #function, line: UInt = #line, column: UInt = #column) {
        let root = content
            .padding(16)
            .frame(width: width, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color(white: 0.22))
            .environment(\.colorScheme, .dark)
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.activityFrozenClock, true)
            .transaction { $0.disablesAnimations = true; $0.animation = nil }
        let host = NSHostingView(rootView: root)
        let appearance = NSAppearance(named: .darkAqua)
        host.appearance = appearance
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        host.frame = CGRect(origin: .zero, size: CGSize(width: width, height: ceil(host.fittingSize.height)))
        window.setContentSize(host.frame.size)
        host.layoutSubtreeIfNeeded()
        host.display()
        let view: NSView = host
        assertSnapshot(of: view, as: .image(precision: 0.995, perceptualPrecision: 0.98), named: name,
                       fileID: fileID, file: file, testName: testName, line: line, column: column)
        window.contentView = nil
    }

    func label(_ s: String) -> some View {
        Text(verbatim: s).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
    }

    /// Compact: 232 pt wide, 37 tall, either side of the camera.
    @Test func islandCompact() {
        assertImage(VStack(alignment: .leading, spacing: 10) {
            ForEach(Self.phases, id: \.0) { name, d in
                HStack(spacing: 16) {
                    HStack {
                        FlightActivityArcCompactLeading(d)
                        Spacer(minLength: 0)
                        FlightActivityArcCompactTrailing(d)
                    }
                    .padding(.leading, 12).padding(.trailing, 13)
                    .frame(width: 232, height: 37)
                    .background(.black, in: Capsule())
                    label(name)
                }
            }
        }, named: "compact", width: 340)
    }

    @Test func islandMinimal() {
        assertImage(HStack(spacing: 12) {
            ForEach(Self.phases, id: \.0) { name, d in
                VStack(spacing: 6) {
                    FlightActivityArcMinimal(d).frame(width: 37, height: 37).background(.black, in: Circle())
                    label(name)
                }
            }
        }, named: "minimal", width: 560)
    }

    /// Expanded: 380 x 160, the camera on the top row.
    @Test func islandExpanded() {
        assertImage(VStack(alignment: .leading, spacing: 12) {
            ForEach(Self.phases, id: \.0) { name, d in
                VStack(alignment: .leading, spacing: 4) {
                    label(name)
                    FlightActivityArcExpanded(d)
                        .frame(width: 380, height: 160)
                        .background(.black)
                        .overlay(alignment: .top) {
                            Capsule().fill(Color(white: 0.06)).frame(width: 126, height: 37).padding(.top, 11)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 46, style: .continuous))
                }
            }
        }, named: "expanded", width: 412)
    }

    /// Lock screen: 380 x 160, 24 pt corners.
    @Test func lockScreen() {
        assertImage(VStack(alignment: .leading, spacing: 12) {
            ForEach(Self.phases, id: \.0) { name, d in
                VStack(alignment: .leading, spacing: 4) {
                    label(name)
                    FlightActivityNightMapCard(d)
                        .frame(width: 380)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }
        }, named: "lockscreen", width: 412)
    }

    /// The small widget: 170 x 170 with the system's 16 pt margins.
    @Test func widgetRing() {
        let cases: [(String, FlightWidgetDisplay)] = [
            ("gate", FlightWidgetDisplay(Self.widgetFlight(.scheduled), at: Self.at(-100))),
            ("noGate", FlightWidgetDisplay(Self.widgetFlight(.scheduled, gate: nil), at: Self.at(-170))),
            ("air", FlightWidgetDisplay(Self.widgetFlight(.enRoute), at: Self.at(250))),
            ("landed", FlightWidgetDisplay(Self.widgetFlight(.landed), at: Self.at(680))),
        ]
        assertImage(LazyVGrid(columns: [GridItem(.fixed(170), spacing: 16), GridItem(.fixed(170))], spacing: 16) {
            ForEach(cases, id: \.0) { _, d in
                NextFlightRingView(d)
                    .padding(16)
                    .frame(width: 170, height: 170)
                    .background(ActivityPalette.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }, named: "ring", width: 388)
    }
}
#endif
