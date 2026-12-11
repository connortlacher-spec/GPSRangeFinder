import Foundation

/// A WGS-84 coordinate. Core deliberately avoids CoreLocation so it can be tested on any platform.
public struct GeoPoint: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public var isValid: Bool {
        latitude.isFinite && longitude.isFinite &&
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

public enum Geo {
    /// Mean Earth radius (IUGG). Error vs. ellipsoid is < 0.5% and far below consumer GPS error at golf distances.
    public static let earthRadius: Double = 6_371_008.8

    @inline(__always) static func rad(_ d: Double) -> Double { d * .pi / 180 }
    @inline(__always) static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Great-circle distance in meters (haversine).
    public static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let dLat = rad(b.latitude - a.latitude)
        let dLon = rad(b.longitude - a.longitude)
        let lat1 = rad(a.latitude), lat2 = rad(b.latitude)
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * atan2(sqrt(h), sqrt(max(0, 1 - h)))
    }

    /// Initial bearing from a to b in degrees, normalized to [0, 360).
    public static func bearing(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let lat1 = rad(a.latitude), lat2 = rad(b.latitude)
        let dLon = rad(b.longitude - a.longitude)
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return normalize(deg(atan2(y, x)))
    }

    /// Point reached by travelling `meters` from `origin` on `bearingDegrees`.
    public static func destination(from origin: GeoPoint, bearing bearingDegrees: Double, meters: Double) -> GeoPoint {
        let δ = meters / earthRadius
        let θ = rad(bearingDegrees)
        let φ1 = rad(origin.latitude), λ1 = rad(origin.longitude)
        let φ2 = asin(sin(φ1) * cos(δ) + cos(φ1) * sin(δ) * cos(θ))
        let λ2 = λ1 + atan2(sin(θ) * sin(δ) * cos(φ1), cos(δ) - sin(φ1) * sin(φ2))
        var lon = deg(λ2)
        lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
        return GeoPoint(latitude: deg(φ2), longitude: lon)
    }

    /// Smallest signed angle a→b in degrees, in (-180, 180].
    public static func angleDifference(_ a: Double, _ b: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }

    public static func normalize(_ degrees: Double) -> Double {
        let d = degrees.truncatingRemainder(dividingBy: 360)
        return d < 0 ? d + 360 : d
    }

    /// Mean of points (fine for small extents like a golf hole; handles antimeridian via reference longitude).
    public static func center(of points: [GeoPoint]) -> GeoPoint? {
        guard let first = points.first else { return nil }
        let proj = LocalProjection(origin: first)
        var x = 0.0, y = 0.0
        for p in points { let v = proj.project(p); x += v.x; y += v.y }
        return proj.unproject(Vec2(x: x / Double(points.count), y: y / Double(points.count)))
    }
}

/// 2D vector in meters (x = east, y = north).
public struct Vec2: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x - b.x, y: a.y - b.y) }
    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x + b.x, y: a.y + b.y) }
    public static func * (a: Vec2, s: Double) -> Vec2 { Vec2(x: a.x * s, y: a.y * s) }
    public func dot(_ o: Vec2) -> Double { x * o.x + y * o.y }
    public func cross(_ o: Vec2) -> Double { x * o.y - y * o.x }
    public var length: Double { (x * x + y * y).squareRoot() }
}

/// Equirectangular projection around an origin. Accurate to centimeters over the ~1 km extent of a hole.
public struct LocalProjection: Sendable {
    public let origin: GeoPoint
    private let mPerDegLat: Double
    private let mPerDegLon: Double

    public init(origin: GeoPoint) {
        self.origin = origin
        mPerDegLat = Geo.rad(1) * Geo.earthRadius
        mPerDegLon = Geo.rad(1) * Geo.earthRadius * cos(Geo.rad(origin.latitude))
    }

    public func project(_ p: GeoPoint) -> Vec2 {
        var dLon = p.longitude - origin.longitude
        if dLon > 180 { dLon -= 360 }
        if dLon < -180 { dLon += 360 }
        return Vec2(x: dLon * mPerDegLon, y: (p.latitude - origin.latitude) * mPerDegLat)
    }

    public func unproject(_ v: Vec2) -> GeoPoint {
        var lon = origin.longitude + v.x / mPerDegLon
        if lon > 180 { lon -= 360 }
        if lon < -180 { lon += 360 }
        return GeoPoint(latitude: origin.latitude + v.y / mPerDegLat, longitude: lon)
    }
}
