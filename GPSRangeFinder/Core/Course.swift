import Foundation

/// Lightweight course entry used in search / nearby lists.
public struct CourseSummary: Codable, Hashable, Identifiable, Sendable {
    /// OSM element id, e.g. "way/123" or "relation/456".
    public var id: String
    public var name: String
    public var center: GeoPoint
    /// Bounding box (south, west, north, east) used to download the course's features.
    public var bounds: GeoBounds?

    public init(id: String, name: String, center: GeoPoint, bounds: GeoBounds? = nil) {
        self.id = id; self.name = name; self.center = center; self.bounds = bounds
    }
}

public struct GeoBounds: Codable, Hashable, Sendable {
    public var south: Double, west: Double, north: Double, east: Double
    public init(south: Double, west: Double, north: Double, east: Double) {
        self.south = south; self.west = west; self.north = north; self.east = east
    }

    public init?(points: [GeoPoint]) {
        guard !points.isEmpty else { return nil }
        south = points.map(\.latitude).min()!
        north = points.map(\.latitude).max()!
        west = points.map(\.longitude).min()!
        east = points.map(\.longitude).max()!
    }

    /// Bounds grown by `meters` on every side.
    public func padded(meters: Double) -> GeoBounds {
        let dLat = meters / 111_320
        let midLat = (south + north) / 2
        let dLon = meters / max(1, 111_320 * cos(midLat * .pi / 180))
        return GeoBounds(south: south - dLat, west: west - dLon, north: north + dLat, east: east + dLon)
    }

    public func contains(_ p: GeoPoint) -> Bool {
        (south...north).contains(p.latitude) && (west...east).contains(p.longitude)
    }

    public var center: GeoPoint { GeoPoint(latitude: (south + north) / 2, longitude: (west + east) / 2) }
}

public struct Course: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var center: GeoPoint
    public var holes: [Hole]

    public init(id: String, name: String, center: GeoPoint, holes: [Hole]) {
        self.id = id; self.name = name; self.center = center; self.holes = holes
    }

    public var totalPar: Int { holes.compactMap(\.par).reduce(0, +) }
    public func hole(_ number: Int) -> Hole? { holes.first { $0.number == number } }
}

public struct Hole: Codable, Hashable, Identifiable, Sendable {
    public var id: Int { number }
    public var number: Int
    public var par: Int?
    public var handicap: Int?
    /// Line of play from tee to green as mapped (first point = tee, last point = green).
    public var path: [GeoPoint]
    public var green: Green?
    public var hazards: [Hazard]

    public init(number: Int, par: Int? = nil, handicap: Int? = nil, path: [GeoPoint] = [], green: Green? = nil, hazards: [Hazard] = []) {
        self.number = number; self.par = par; self.handicap = handicap
        self.path = path; self.green = green; self.hazards = hazards
    }

    public var tee: GeoPoint? { path.first }

    /// The best available green center: mapped green, else the end of the hole line.
    public var greenCenter: GeoPoint? { green?.center ?? path.last }

    /// Hole length along its mapped path, in meters.
    public var lengthMeters: Double? {
        guard path.count >= 2 else { return nil }
        return zip(path, path.dropFirst()).reduce(0) { $0 + Geo.distance($1.0, $1.1) }
    }

    /// Direction the hole plays, tee → green, in degrees. Used to orient the map.
    public var playingBearing: Double? {
        guard let tee, let g = greenCenter, Geo.distance(tee, g) > 1 else { return nil }
        return Geo.bearing(tee, g)
    }
}

public struct Green: Codable, Hashable, Sendable {
    /// Outline (may be empty when the user set only a center by hand).
    public var outline: [GeoPoint]
    public var center: GeoPoint

    public init(outline: [GeoPoint]) {
        self.outline = outline
        let centroid = Polygon.centroid(outline) ?? Geo.center(of: outline) ?? GeoPoint(latitude: 0, longitude: 0)
        // A crescent / L-shaped green can have its centroid off the putting surface.
        self.center = Polygon.contains(outline, centroid) ? centroid : (Polygon.interiorPoint(outline, near: centroid) ?? centroid)
    }

    public init(center: GeoPoint) {
        self.outline = []
        self.center = center
    }
}

public struct Hazard: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case bunker, water }
    public var id: String
    public var kind: Kind
    public var outline: [GeoPoint]

    public init(id: String, kind: Kind, outline: [GeoPoint]) {
        self.id = id; self.kind = kind; self.outline = outline
    }

    public var center: GeoPoint? { Polygon.centroid(outline) ?? Geo.center(of: outline) }
}
