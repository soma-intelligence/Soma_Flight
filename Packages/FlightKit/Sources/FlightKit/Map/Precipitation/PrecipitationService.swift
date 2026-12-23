import CoreGraphics
import Foundation
import ImageIO

/// How hard it rains or snows over the whole Earth at one hour, a step per cell (`PrecipitationGrid.steps`). Row 0 is
/// the north pole, column 0 is 180 degrees west.
public struct PrecipitationGrid: Sendable, Equatable {
    public var width: Int
    public var height: Int
    public var steps: [UInt8]
    /// The hour the forecast is for.
    public var validAt: Date

    /// The rate each step starts at, in mm per hour; step 0 is dry.
    public static let rates: [Double] = [0, 0.01, 0.05, 0.1, 0.5, 1, 5, 10, 20, 50]

    public init(width: Int, height: Int, steps: [UInt8], validAt: Date) {
        precondition(steps.count == width * height)
        self.width = width; self.height = height; self.steps = steps; self.validAt = validAt
    }
}

/// Where the globe's rain layer comes from.
public protocol PrecipitationService: Sendable {
    /// The world's precipitation for the hour `date` falls in.
    func precipitation(at date: Date) async throws -> PrecipitationGrid
}

/// Environment and Climate Change Canada's global forecast (GDPS, 15 km, a step every hour), one picture of the
/// whole Earth from its open WMS: free, no key, commercial use allowed with the credit in Acknowledgements.
/// The request says nothing about the user or their flights.
public struct GeoMetPrecipitationService: PrecipitationService {
    enum Failure: Error { case badResponse, unreadable }

    static let size = (width: 1440, height: 720)
    /// The colour the service paints each step with, from the driest up (style PRECIPPRTMMH).
    static let palette: [SIMD3<Int>] = [
        SIMD3(0, 0, 127), SIMD3(0, 0, 232), SIMD3(0, 126, 254), SIMD3(25, 253, 229), SIMD3(153, 254, 101),
        SIMD3(254, 229, 0), SIMD3(254, 101, 0), SIMD3(232, 0, 0), SIMD3(127, 0, 0),
    ]
    private let session: URLSession

    public init(session: URLSession = .shared) { self.session = session }

    static func hour(of date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
    }

    static func url(at date: Date) -> URL {
        var parts = URLComponents(string: "https://geo.weather.gc.ca/geomet")!
        parts.queryItems = [
            "service": "WMS", "version": "1.3.0", "request": "GetMap", "layers": "GDPS_15km_PrecipRate",
            "styles": "PRECIPPRTMMH", "crs": "EPSG:4326", "bbox": "-90,-180,90,180",
            "width": "\(size.width)", "height": "\(size.height)", "format": "image/png", "transparent": "true",
            "time": hour(of: date).formatted(.iso8601),
        ].sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url!
    }

    public func precipitation(at date: Date) async throws -> PrecipitationGrid {
        let (data, response) = try await session.data(for: URLRequest(url: Self.url(at: date), timeoutInterval: 20))
        // An error comes back as XML, sometimes with a 200.
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.mimeType == "image/png" else {
            throw Failure.badResponse
        }
        return try Self.grid(png: data, validAt: Self.hour(of: date))
    }

    static func grid(png: Data, validAt: Date) throws -> PrecipitationGrid {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == size.width, image.height == size.height else { throw Failure.unreadable }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        // Drawn in the picture's own colour space, so no conversion moves a colour off the palette.
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { throw Failure.unreadable }
        var steps = [UInt8](repeating: 0, count: w * h)
        for i in steps.indices where pixels[i * 4 + 3] > 127 {
            let c = SIMD3(Int(pixels[i * 4]), Int(pixels[i * 4 + 1]), Int(pixels[i * 4 + 2]))
            var best = (step: 0, distance: Int.max)
            for (n, p) in palette.enumerated() {
                let d = c &- p, distance = (d &* d).wrappedSum()
                if distance < best.distance { best = (n + 1, distance) }
            }
            steps[i] = UInt8(best.step)
        }
        return PrecipitationGrid(width: w, height: h, steps: steps, validAt: validAt)
    }
}

/// No rain layer (previews).
public struct UnavailablePrecipitationService: PrecipitationService {
    struct Unavailable: Error {}
    public init() {}
    public func precipitation(at date: Date) async throws -> PrecipitationGrid { throw Unavailable() }
}

/// A few made-up fronts, for `-useFakes` and tests.
public struct FakePrecipitationService: PrecipitationService {
    public init() {}

    public func precipitation(at date: Date) async throws -> PrecipitationGrid {
        // Centre, half width and height in degrees, slant, and the step at the middle.
        let fronts: [(lat: Double, lon: Double, w: Double, h: Double, slant: Double, peak: Double)] = [
            (47, -128, 9, 4, 0.5, 7), (38, -88, 11, 3.5, 0.7, 8), (52, -32, 14, 5, 0.4, 7), (50, 6, 7, 3, -0.3, 6),
            (4, 105, 12, 5, 0.1, 8), (-12, -58, 10, 6, 0, 8), (35, 138, 6, 3, 0.8, 6),
        ]
        let w = 720, h = 360
        var steps = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let lat = 90 - (Double(y) + 0.5) / 2
            for x in 0..<w {
                let lon = (Double(x) + 0.5) / 2 - 180
                let value = fronts.map { f -> Double in
                    let dx = (lon - f.lon) / f.w, dy = (lat - f.lat - f.slant * (lon - f.lon)) / f.h
                    return f.peak * (1 - dx * dx - dy * dy)
                }.max() ?? 0
                steps[y * w + x] = UInt8(max(0, value))
            }
        }
        return PrecipitationGrid(width: w, height: h, steps: steps, validAt: GeoMetPrecipitationService.hour(of: date))
    }
}
