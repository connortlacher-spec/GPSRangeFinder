import Foundation
@testable import RangeFinderCore

/// Local metric frame used to build test geometry: x meters east, y meters north of (40, -75).
enum Frame {
    static let origin = GeoPoint(latitude: 40, longitude: -75)
    static let proj = LocalProjection(origin: origin)
    static func p(_ x: Double, _ y: Double) -> GeoPoint { proj.unproject(Vec2(x: x, y: y)) }
    static func rect(x0: Double, y0: Double, x1: Double, y1: Double) -> [GeoPoint] {
        [p(x0, y0), p(x1, y0), p(x1, y1), p(x0, y1), p(x0, y0)]
    }
}

enum Fixtures {
    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }

    static let summary = CourseSummary(
        id: "way/1000", name: "Test Links", center: Frame.p(100, 400),
        bounds: GeoBounds(points: [Frame.p(-300, -100), Frame.p(500, 900)])
    )

    static func course() throws -> Course {
        try OSM.parseCourse(data("course"), summary: summary)
    }
}
