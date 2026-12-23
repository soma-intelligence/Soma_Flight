import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import FlightKit

/// Where `AircraftImage` takes its picture from: always a photoreal side view.
struct AircraftImageTests {
    /// A PNG of `width` by `height` px, a grey block on transparency (`inset` px of clear margin).
    static func png(width: Int, height: Int, inset: Int = 1, gray: CGFloat = 0.2) -> Data {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
        ctx.fill(CGRect(x: inset, y: inset, width: width - 2 * inset, height: height - 2 * inset))
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    static func asset(width: Int, height: Int, inset: Int = 1, gray: CGFloat = 0.2) -> BrandAsset {
        BrandAsset(data: png(width: width, height: height, inset: inset, gray: gray), format: "png", version: "v1")
    }

    @Test func accessibilityLabelNamesTheColours() {
        let reference = ReferenceData.bundled()
        #expect(AircraftImage.label(airline: reference.airline("DAL"), type: reference.type("A321")) == "Airbus A321 in Delta colours")
        #expect(AircraftImage.label(airline: reference.airline("AFR"), type: reference.type("A359")).hasSuffix("in Air France colours"))
        #expect(AircraftImage.label(airline: nil, type: reference.type("A321")) == "Airbus A321")
    }

    @Test func aircraftImagePrefersProvider() async {
        let reference = ReferenceData.bundled()
        let side = Self.asset(width: 400, height: 100)
        let service = FakeBrandAssetService(seeded: [("UAL", .sideView, side)], type: "B77W")
        let source = await AircraftImage.source(airline: reference.airline("UAL"), type: reference.type("B77W"),
                                                service: service)
        #expect(source == .provider(side))
        // Clear margins are cropped before the shape is judged: a 400 x 200 canvas holding a 380 x 80 plane.
        let padded = BrandAsset(data: Self.png(width: 400, height: 200, inset: 0), format: "png", version: "v1")
        #expect(ProviderSideView.prepare(padded) == nil, "2:1 is no profile")
        let plane = Self.paddedPlane()
        let art = ProviderSideView.prepare(plane)
        #expect(art != nil)
        #expect(abs((art?.aspect ?? 0) - 380.0 / 80) < 0.1)
    }

    /// 400 x 200 transparent canvas with a 380 x 80 block in it (5:1 once cropped).
    static func paddedPlane() -> BrandAsset {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.8, green: 0.8, blue: 0.8, alpha: 1))
        ctx.fill(CGRect(x: 10, y: 60, width: 380, height: 80))
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return BrandAsset(data: data as Data, format: "png", version: "v1")
    }

    /// Never a drawing: whatever the service lacks, a bundled photoreal side view stands in.
    @Test func aircraftImageFallsBackToBundledSideViews() async {
        let reference = ReferenceData.bundled()
        let service = FakeBrandAssetService(seeded: [("UAL", .sideView, Self.asset(width: 400, height: 100))], type: "B77W")
        // Another type: the bundled United 787-9.
        let other = await AircraftImage.source(airline: reference.airline("UAL"), type: reference.type("B789"),
                                               service: service)
        #expect(other == .bundled("UAL-B789"))
        // Lufthansa City Airlines (VL, the MRS flight) flies Lufthansa's livery: Lufthansa's A320neo.
        #expect(reference.airline("VL")?.id == "LHX")
        let lhx = await AircraftImage.source(airline: reference.airline("VL"), type: reference.type("A20N"), service: service)
        #expect(lhx == .bundled("DLH-A20N"))
        // No airline, or no type: a plain white aircraft.
        let none = await AircraftImage.source(airline: nil, type: nil, service: service)
        #expect(none == .bundled("ZZZ-A320"))
        let plain = await AircraftImage.source(airline: nil, type: reference.type("B789"), service: service)
        #expect(plain == .bundled("ZZZ-B789"))
        // A square "side view" is no profile: the bundled one shows instead.
        let square = FakeBrandAssetService(seeded: [("UAL", .sideView, Self.asset(width: 200, height: 200))], type: "B77W")
        let fallback = await AircraftImage.source(airline: reference.airline("UAL"), type: reference.type("B77W"),
                                                  service: square)
        #expect(fallback == .bundled("UAL-B77W"))
    }

    @Test func sideViewFallbackChain() {
        // Exact pair, then the parent's, then plain white, then the family's closest type.
        #expect(BundledSideViews.fallbackKey("UAL", type: "B38M") == "UAL-B38M")
        #expect(BundledSideViews.fallbackKey("LHX", type: "A319") == "DLH-A319")
        #expect(BundledSideViews.fallbackKey("QQQ", type: "A359") == "ZZZ-A359")
        #expect(BundledSideViews.fallbackKey("DLH", type: "A21N") == "DLH-A21N")
        // Unknown type of a known family: the family's common type, in the airline's colours.
        #expect(BundledSideViews.fallbackKey("UAL", family: .b787) == "UAL-B789")
        // No type: the airline's first bundled pair, its parent's, else a plain A320.
        #expect(BundledSideViews.fallbackKey("UAL", type: nil)?.hasPrefix("UAL-") == true)
        #expect(BundledSideViews.fallbackKey("EJU", type: "")?.hasPrefix("EZY-") == true)
        #expect(BundledSideViews.fallbackKey(nil, type: nil) == "ZZZ-A320")
        #expect(AirlineParents.chain("TAX") == ["TAX", "XAX", "AXM"])
        #expect(AirlineParents.chain("dlh") == ["DLH"])
    }

    @Test func everyBundledTypeHasAPlainSideViewAndJetsFallBackToAJet() {
        let pairs = BundledSideViews.pairs
        let missing = ReferenceData.bundled().types.map(\.id).filter { !pairs.contains("ZZZ-\($0)") }
        #expect(missing.isEmpty, "types with no plain side view: \(missing)")
        // A business jet the list does not know draws as a business jet, never as an A320.
        #expect(BundledSideViews.fallbackKey("QQQ", family: .bizjet) == "ZZZ-CL35")
        #expect(BundledSideViews.fallbackKey(nil, type: "GLF6") == "ZZZ-GLF6")
    }
}
