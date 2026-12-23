import CoreGraphics
import SwiftUI
import Testing
import FlightCore
@testable import FlightKit

/// The blueprint line style of the cabin plan: line art with no fill.
@MainActor
struct BlueprintTests {
    /// RGBA bytes of a rendered view at 1x, top row first.
    struct Bitmap {
        var width: Int
        var height: Int
        var bytes: [UInt8]

        @MainActor init?<V: View>(_ view: V) {
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            guard let cg = renderer.cgImage else { return nil }
            width = cg.width; height = cg.height
            var data = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            let ok = data.withUnsafeMutableBytes { buf -> Bool in
                guard let ctx = CGContext(data: buf.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                          bytesPerRow: cg.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
                return true
            }
            guard ok else { return nil }
            bytes = data
        }

        func rgb(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let i = (y * width + x) * 4
            return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]))
        }

        /// Pixels further than `tolerance` from `colour` in any channel.
        func count(differingFrom colour: (Int, Int, Int), tolerance: Int = 6) -> Int {
            var n = 0
            for y in 0..<height {
                for x in 0..<width {
                    let c = rgb(x, y)
                    if abs(c.0 - colour.0) > tolerance || abs(c.1 - colour.1) > tolerance || abs(c.2 - colour.2) > tolerance { n += 1 }
                }
            }
            return n
        }
    }

    /// Theme.blueprint as bytes (0x2F6BBA).
    static let panel = (0x2F, 0x6B, 0xBA)

    static func close(_ a: (Int, Int, Int), _ b: (Int, Int, Int), _ tolerance: Int = 6) -> Bool {
        abs(a.0 - b.0) <= tolerance && abs(a.1 - b.1) <= tolerance && abs(a.2 - b.2) <= tolerance
    }

    @Test func blueprintHasNoFill() throws {
        // Cabin plan: the outline's middle band and a seat's backrest stay paper.
        let cabin = try #require(Bitmap(CabinOutline().stroke(Theme.blueprintInk, lineWidth: 1)
            .frame(width: 360, height: 110).background(Theme.blueprint)))
        #expect(cabin.count(differingFrom: Self.panel) > 200)
        for y in stride(from: 33, to: 77, by: 3) {
            for x in stride(from: 36, to: 270, by: 3) {
                let c = cabin.rgb(x, y)
                #expect(Self.close(c, Self.panel), "cabin fill at \(x), \(y): \(c)")
            }
        }
        for position in [SeatGlyph.Position.aisle, .middle, .window] {
            let seat = try #require(Bitmap(SeatGlyph(position: position).stroke(Theme.blueprintInk, lineWidth: 1.2)
                .frame(width: 39, height: 30).background(Theme.blueprint)))
            #expect(seat.count(differingFrom: Self.panel) > 40)
            // Backrest centre: x 19.5, y 0.31 of the height.
            #expect(Self.close(seat.rgb(19, 9), Self.panel), "\(position) seat filled")
        }
    }

    @Test func classBarStacksFromXXXLarge() {
        #expect(!CabinPlan.stacksClasses(.large))
        #expect(!CabinPlan.stacksClasses(.xxLarge))
        #expect(CabinPlan.stacksClasses(.xxxLarge))
        #expect(CabinPlan.stacksClasses(.accessibility5))
    }

    @Test func cabinPlanShowsOnlyWhatItKnows() throws {
        let plan = try #require(Bitmap(CabinPlan(classes: SeatClassCounts(economy: 22, premiumEconomy: 4, business: 3, first: 4, private: 0),
                                                 positions: PositionCounts(window: 17, middle: 1, aisle: 20, pilot: 0, captain: 0, jumpseat: 0),
                                                 favourite: ("Favorite seat", "12A (1 time)"))
            .frame(width: 393).background(Theme.blueprint)))
        #expect(plan.count(differingFrom: Self.panel) > 1000)
        // Nothing to show: no class bar, no seats.
        let empty = SeatClassCounts(economy: 0, premiumEconomy: 0, business: 0, first: 0, private: 0)
        #expect(!CabinPlan.hasClasses(empty))
        #expect(!CabinPlan.hasSeats(PositionCounts(window: 0, middle: 0, aisle: 0, pilot: 0, captain: 0, jumpseat: 0), hasFavourite: false))
        #expect(CabinPlan.hasSeats(PositionCounts(window: 0, middle: 0, aisle: 0, pilot: 0, captain: 0, jumpseat: 0), hasFavourite: true))
    }
}
