import Foundation
import MapKit

/// How hard it falls, as the globe paints it.
public enum PrecipitationLevel: Int, CaseIterable, Sendable {
    /// From 0.5, 1 and 5 mm per hour.
    case light, steady, heavy

    /// The first grid step in it (`PrecipitationGrid.rates`).
    var firstStep: Int {
        switch self {
        case .light: 4
        case .steady: 5
        case .heavy: 6
        }
    }
}

/// The world's rain and snow at one hour, as areas the globe fills. SwiftUI's map has no picture overlay, so the grid
/// becomes outlines.
public struct PrecipitationMap: Equatable, Sendable {
    /// One area, never changed once made (which is what makes sharing its polygon safe).
    struct Area: Identifiable, @unchecked Sendable {
        let id: Int
        let level: PrecipitationLevel
        let polygon: MKPolygon
    }

    let areas: [Area]
    public let validAt: Date

    public static func == (a: Self, b: Self) -> Bool { a.validAt == b.validAt && a.areas.count == b.areas.count }

    /// The most areas drawn per level, the largest first: MapKit draws each as its own overlay.
    static let areaLimit = 220
    /// Smaller areas are left out, in square degrees at the equator.
    static let smallestArea = 1.0

    public init(_ grid: PrecipitationGrid) {
        let field = Field(grid)
        var areas: [Area] = []
        for level in PrecipitationLevel.allCases {
            let shapes = field.shapes(over: Double(level.firstStep) - 0.5)
                .filter { $0.size >= Self.smallestArea }
                .sorted { $0.size > $1.size }
                .prefix(Self.areaLimit)
            for shape in shapes {
                let holes = shape.holes.map { MKPolygon(coordinates: $0, count: $0.count) }
                areas.append(Area(id: areas.count, level: level,
                                  polygon: MKPolygon(coordinates: shape.outline, count: shape.outline.count, interiorPolygons: holes)))
            }
        }
        self.areas = areas
        validAt = grid.validAt
    }
}

extension PrecipitationMap {
    struct Shape {
        var outline: [CLLocationCoordinate2D]
        var holes: [[CLLocationCoordinate2D]]
        /// Square degrees, narrowed by the latitude.
        var size: Double
    }

    /// The grid smoothed to half a degree, with a dry border so every outline closes.
    struct Field {
        private let w: Int, h: Int
        private let cell: Double
        private let v: [Double]

        init(_ grid: PrecipitationGrid) {
            let k = max(1, grid.width / 720)
            let gw = grid.width / k, gh = grid.height / k
            var cells = [Double](repeating: 0, count: gw * gh)
            for y in 0..<gh {
                for x in 0..<gw {
                    // The hardest rain in the cell: an average would wash the showers out.
                    var most: UInt8 = 0
                    for j in 0..<k { for i in 0..<k { most = max(most, grid.steps[(y * k + j) * grid.width + x * k + i]) } }
                    cells[y * gw + x] = Double(most)
                }
            }
            w = gw + 2; h = gh + 2; cell = 360 / Double(gw)
            var v = [Double](repeating: 0, count: w * h)
            for y in 0..<gh {
                for x in 0..<gw {
                    var sum = 0.0
                    for j in -1...1 {
                        let row = min(max(y + j, 0), gh - 1) * gw
                        for i in -1...1 {
                            // The world wraps, so weather over the date line is smoothed like the rest.
                            sum += cells[row + (x + i + gw) % gw] * Double((2 - abs(i)) * (2 - abs(j)))
                        }
                    }
                    v[(y + 1) * w + x + 1] = sum / 16
                }
            }
            self.v = v
        }

        private func coordinate(_ p: SIMD2<Double>) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: min(85, max(-85, 90 - (p.y - 0.5) * cell)),
                                   longitude: min(180, max(-180, (p.x - 0.5) * cell - 180)))
        }

        /// The areas where the field is over `t`: marching squares, wet on the right of every step.
        func shapes(over t: Double) -> [Shape] {
            // An edge between two grid points: even numbers run east, odd ones south.
            func east(_ x: Int, _ y: Int) -> Int { (y * w + x) * 2 }
            func south(_ x: Int, _ y: Int) -> Int { (y * w + x) * 2 + 1 }
            var next: [Int: Int] = [:]
            for y in 0..<h - 1 {
                for x in 0..<w - 1 {
                    let i = y * w + x
                    let nw = v[i] > t, ne = v[i + 1] > t, sw = v[i + w] > t, se = v[i + w + 1] > t
                    if nw == ne, ne == sw, sw == se { continue }
                    let n = east(x, y), s = east(x, y + 1), we = south(x, y), e = south(x + 1, y)
                    // Round the cell clockwise, each run of wet corners starts at a side where dry turns wet and ends
                    // at one where wet turns dry. The outline crosses from its end to its start, wet on the right.
                    let corners = [nw, ne, se, sw], sides = [n, e, s, we]
                    for c in 0..<4 where !corners[c] && corners[(c + 1) % 4] {
                        var o = (c + 1) % 4
                        while !(corners[o] && !corners[(o + 1) % 4]) { o = (o + 1) % 4 }
                        next[sides[o]] = sides[c]
                    }
                }
            }
            func point(_ edge: Int) -> SIMD2<Double> {
                let i = edge / 2, x = i % w, y = i / w, isSouth = edge % 2 == 1
                let a = v[i], b = v[isSouth ? i + w : i + 1], f = (t - a) / (b - a)
                return SIMD2(Double(x) + (isSouth ? 0 : f), Double(y) + (isSouth ? f : 0))
            }
            var outlines: [(ring: [SIMD2<Double>], area: Double)] = [], holes: [[SIMD2<Double>]] = []
            while let start = next.keys.first {
                var ring: [SIMD2<Double>] = [], edge = start
                while let to = next.removeValue(forKey: edge) { ring.append(point(edge)); edge = to }
                let area = Self.area(ring)
                // Clockwise on screen (y down) is a positive area: the outside of a wet area.
                if area > 0 { outlines.append((ring, area)) } else if -area * cell * cell >= PrecipitationMap.smallestArea { holes.append(ring) }
            }
            var inside: [Int: [[SIMD2<Double>]]] = [:]
            outlines.sort { $0.area < $1.area }
            for hole in holes {
                // The smallest outline around it.
                if let owner = outlines.firstIndex(where: { $0.area > -Self.area(hole) && Self.contains($0.ring, hole[0]) }) {
                    inside[owner, default: []].append(hole)
                }
            }
            return outlines.enumerated().map { n, o in
                let middle = o.ring.reduce(SIMD2()) { $0 + $1 } / Double(o.ring.count)
                return Shape(outline: o.ring.map(coordinate), holes: (inside[n] ?? []).map { $0.map(coordinate) },
                             size: o.area * cell * cell * cos(coordinate(middle).latitude * .pi / 180))
            }
        }

        static func area(_ ring: [SIMD2<Double>]) -> Double {
            var sum = 0.0
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                sum += a.x * b.y - b.x * a.y
            }
            return sum / 2
        }

        static func contains(_ ring: [SIMD2<Double>], _ p: SIMD2<Double>) -> Bool {
            var inside = false
            var j = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[j]
                if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
                j = i
            }
            return inside
        }
    }
}
