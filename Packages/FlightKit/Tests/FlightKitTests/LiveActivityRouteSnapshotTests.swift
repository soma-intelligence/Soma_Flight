#if os(macOS)
import AppKit
import Foundation
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import FlightKit

/// Renders the route Live Activity (FL-29) in every phase into docs/live-activity-fl29/, at the iPhone 17
/// Pro's island and lock screen sizes, for a look without a simulator. Off by default:
///
///     SNAPSHOTS=1 swift test --package-path Packages/FlightKit --filter LiveActivityRouteSnapshotTests
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SNAPSHOTS"] == "1"))
struct LiveActivityRouteSnapshotTests {
    static let outDir: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "docs/live-activity-fl29")

    let now = Date(timeIntervalSince1970: 1_792_770_120)
    func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    var attributes: FlightActivityAttributes {
        FlightActivityAttributes(flightId: UUID(), ident: "AF84", originIata: "CDG", destinationIata: "SFO",
                                 scheduledOut: at(-200), scheduledIn: at(460),
                                 originTimeZone: "Europe/Paris", destinationTimeZone: "America/Los_Angeles")
    }

    /// Each phase with the times moved so the scene reads right at `now`.
    var phases: [(String, FlightActivityDisplay)] {
        func d(_ a: FlightActivityAttributes, _ s: FlightActivityAttributes.ContentState) -> FlightActivityDisplay {
            FlightActivityDisplay(a, s, now: now)
        }
        var gate = attributes; gate.scheduledOut = at(45); gate.scheduledIn = at(700)
        var late = attributes
        late.scheduledOut = at(-230); late.scheduledIn = at(380)
        var landed = attributes; landed.scheduledOut = at(-660); landed.scheduledIn = at(-10)
        return [
            ("gate", d(gate, .init(status: .scheduled, gateOrigin: "K42", estimatedOut: at(45), estimatedIn: at(700)))),
            ("nogate", d(gate, .init(status: .scheduled, estimatedOut: at(45), estimatedIn: at(700)))),
            ("air", d(attributes, .init(status: .enRoute, gateOrigin: "K42", gateDestination: "G91",
                                        estimatedOut: at(-195), estimatedIn: at(468), progress: 0.3))),
            ("late", d(late, .init(status: .enRoute, gateOrigin: "K42", gateDestination: "G91",
                                   estimatedOut: at(-190), estimatedIn: at(420), progress: 0.32))),
            ("landed", d(landed, .init(status: .landed, gateDestination: "G91", estimatedOut: at(-650), estimatedIn: at(-2)))),
            ("canceled", d(gate, .init(status: .canceled, gateOrigin: "K42", estimatedOut: at(45), estimatedIn: at(700)))),
        ]
    }

    func render<V: View>(_ name: String, @ViewBuilder _ content: () -> V) throws {
        let view = content().padding(16).background(Color(white: 0.35)).environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        var image: CGImage?
        NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance { image = renderer.cgImage }
        let cg = try #require(image)
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let url = Self.outDir.appending(path: "\(name).png")
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        #expect(CGImageDestinationFinalize(dest))
    }

    /// The expanded island as iOS 27 lays it out on an iPhone 17 Pro: a 371 x 160 pt black shape, the
    /// sensor row on top, the bottom region (347 x 96 pt) below it.
    func island(_ d: FlightActivityDisplay) -> some View {
        VStack(spacing: 0) {
            Color.black.frame(height: 50)
            FlightActivityRouteExpanded(d).frame(width: 347)
            Color.black.frame(height: 4)
        }
        .frame(width: 371)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 46, style: .continuous))
    }

    @Test func everyPhase() throws {
        try render("phases") {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(phases, id: \.0) { name, d in
                    HStack(alignment: .top, spacing: 20) {
                        island(d)
                        FlightActivityRouteLockScreen(d).frame(width: 364)
                            .background(Color(red: 0.02, green: 0.027, blue: 0.047))
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        HStack {
                            FlightActivityRouteCompactLeading(d)
                            Spacer()
                            FlightActivityRouteCompactTrailing(d)
                        }
                        .padding(.horizontal, 14)
                        .frame(width: 250, height: 37)
                        .background(Capsule().fill(.black))
                    }
                }
            }
        }
    }
}
#endif
