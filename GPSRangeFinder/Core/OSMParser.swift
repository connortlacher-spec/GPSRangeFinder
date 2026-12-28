import Foundation

/// Builds the Overpass queries and turns Overpass JSON into `Course` / `CourseSummary` values.
public enum OSM {

    // MARK: Queries

    /// Golf courses within `radiusMeters` of a point (or whose name matches `name`, if given).
    public static func nearbyCoursesQuery(around p: GeoPoint, radiusMeters: Int = 25_000, name: String? = nil) -> String {
        var filter = "[\"leisure\"=\"golf_course\"]"
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            filter += "[\"name\"~\"\(escapeRegex(name))\",i]"
        }
        return """
        [out:json][timeout:25];
        (
          way\(filter)(around:\(radiusMeters),\(p.latitude),\(p.longitude));
          relation\(filter)(around:\(radiusMeters),\(p.latitude),\(p.longitude));
        );
        out tags center bb;
        """
    }

    /// All features needed to play a course: its outline, holes, greens and hazards.
    public static func courseFeaturesQuery(for summary: CourseSummary) -> String {
        // Without a bounding box (point-mapped course) search a generous area around its center.
        let b = summary.bounds?.padded(meters: 150) ?? GeoBounds(points: [summary.center])!.padded(meters: 1_200)
        let bbox = "\(b.south),\(b.west),\(b.north),\(b.east)"
        let parts = summary.id.split(separator: "/")
        let selfSelector: String
        if parts.count == 2, let n = Int(parts[1]), parts[0] == "way" || parts[0] == "relation" {
            selfSelector = "\(parts[0])(\(n));"
        } else {
            selfSelector = ""
        }
        return """
        [out:json][timeout:40];
        (
          \(selfSelector)
          way["golf"~"^(hole|green|bunker|water_hazard|lateral_water_hazard)$"](\(bbox));
          relation["golf"~"^(green|bunker|water_hazard|lateral_water_hazard)$"](\(bbox));
          way["natural"="water"](\(bbox));
          relation["natural"="water"](\(bbox));
        );
        out geom;
        """
    }

    static func escapeRegex(_ s: String) -> String {
        let special = Set("\\^$.|?*+()[]{}\"")
        return String(s.flatMap { special.contains($0) ? ["\\", $0] : [$0] })
    }

    // MARK: Raw JSON

    struct Response: Decodable { var elements: [Element] }

    struct Element: Decodable {
        var type: String
        var id: Int64
        var tags: [String: String]?
        var lat: Double?
        var lon: Double?
        var center: LatLon?
        var bounds: Bounds?
        var geometry: [LatLon?]?
        var members: [Member]?

        var key: String { "\(type)/\(id)" }
        func tag(_ k: String) -> String? { tags?[k] }
    }

    struct Member: Decodable {
        var type: String
        var role: String?
        var geometry: [LatLon?]?
    }

    struct LatLon: Decodable {
        var lat: Double
        var lon: Double
        var point: GeoPoint { GeoPoint(latitude: lat, longitude: lon) }
    }

    struct Bounds: Decodable { var minlat, minlon, maxlat, maxlon: Double }

    public enum ParseError: Error, Equatable { case invalidJSON, noHoles }

    // MARK: Course list

    public static func parseCourseList(_ data: Data, sortedFrom origin: GeoPoint? = nil) throws -> [CourseSummary] {
        let response: Response
        do { response = try JSONDecoder().decode(Response.self, from: data) } catch { throw ParseError.invalidJSON }

        var seen = Set<String>()
        var list: [CourseSummary] = []
        for e in response.elements {
            guard e.tag("leisure") == "golf_course", !seen.contains(e.key) else { continue }
            let center: GeoPoint
            if let c = e.center { center = c.point }
            else if let lat = e.lat, let lon = e.lon { center = GeoPoint(latitude: lat, longitude: lon) }
            else if let b = e.bounds { center = GeoPoint(latitude: (b.minlat + b.maxlat) / 2, longitude: (b.minlon + b.maxlon) / 2) }
            else { continue }
            let bounds = e.bounds.map { GeoBounds(south: $0.minlat, west: $0.minlon, north: $0.maxlat, east: $0.maxlon) }
            let name = e.tag("name") ?? e.tag("official_name") ?? "Unnamed course"
            seen.insert(e.key)
            list.append(CourseSummary(id: e.key, name: name, center: center, bounds: bounds))
        }
        if let origin {
            list.sort { Geo.distance(origin, $0.center) < Geo.distance(origin, $1.center) }
        }
        return list
    }

    // MARK: Course features

    public static func parseCourse(_ data: Data, summary: CourseSummary) throws -> Course {
        let response: Response
        do { response = try JSONDecoder().decode(Response.self, from: data) } catch { throw ParseError.invalidJSON }

        var outlines: [[GeoPoint]] = []
        var rawHoles: [(number: Int, par: Int?, hcp: Int?, path: [GeoPoint])] = []
        var greens: [Green] = []
        var hazards: [Hazard] = []

        for e in response.elements {
            if e.key == summary.id {
                outlines = rings(of: e)
                continue
            }
            let golf = e.tag("golf")
            switch golf {
            case "hole":
                guard let ref = e.tag("ref"), let n = leadingInt(ref), (1...36).contains(n) else { continue }
                let path = line(of: e)
                guard path.count >= 2 else { continue }
                rawHoles.append((n, e.tag("par").flatMap(leadingInt), e.tag("handicap").flatMap(leadingInt), path))
            case "green":
                for r in rings(of: e) where r.count >= 3 { greens.append(Green(outline: r)) }
            case "bunker":
                for (i, r) in rings(of: e).enumerated() where r.count >= 3 {
                    hazards.append(Hazard(id: "\(e.key)#\(i)", kind: .bunker, outline: r))
                }
            case "water_hazard", "lateral_water_hazard":
                for (i, r) in rings(of: e).enumerated() where r.count >= 3 {
                    hazards.append(Hazard(id: "\(e.key)#\(i)", kind: .water, outline: r))
                }
            default:
                if e.tag("natural") == "water" {
                    for (i, r) in rings(of: e).enumerated() where r.count >= 3 {
                        hazards.append(Hazard(id: "\(e.key)#\(i)", kind: .water, outline: r))
                    }
                }
            }
        }

        // Keep only holes that belong to this course (neighbouring courses often fall inside the bbox).
        if !outlines.isEmpty {
            rawHoles = rawHoles.filter { h in
                let inside = h.path.filter { p in outlines.contains { Polygon.contains($0, p) } }.count
                return Double(inside) / Double(h.path.count) >= 0.5
            }
        }

        // One hole per number: prefer the one closest to the course center.
        var byNumber: [Int: (par: Int?, hcp: Int?, path: [GeoPoint])] = [:]
        for h in rawHoles {
            if let existing = byNumber[h.number] {
                let dNew = Geo.distance(Geo.center(of: h.path) ?? summary.center, summary.center)
                let dOld = Geo.distance(Geo.center(of: existing.path) ?? summary.center, summary.center)
                if dNew >= dOld { continue }
            }
            byNumber[h.number] = (h.par, h.hcp, h.path)
        }
        guard !byNumber.isEmpty else { throw ParseError.noHoles }

        let holes: [Hole] = byNumber.keys.sorted().map { n in
            let h = byNumber[n]!
            let green = matchGreen(for: h.path, greens: greens)
            let holeHazards = hazards.filter { isNear(hazard: $0, path: h.path, green: green) }
            return Hole(number: n, par: h.par, handicap: h.hcp, path: h.path, green: green, hazards: holeHazards)
        }

        let center = Geo.center(of: holes.flatMap(\.path)) ?? summary.center
        return Course(id: summary.id, name: summary.name, center: center, holes: holes)
    }

    /// The green that contains the end of the hole line, else the nearest one within 60 m.
    static func matchGreen(for path: [GeoPoint], greens: [Green]) -> Green? {
        guard let end = path.last else { return nil }
        if let containing = greens.first(where: { Polygon.contains($0.outline, end) }) { return containing }
        let nearest = greens.min { Geo.distance($0.center, end) < Geo.distance($1.center, end) }
        if let nearest, Geo.distance(nearest.center, end) <= 60 { return nearest }
        return nil
    }

    /// A hazard belongs to a hole if it lies within 55 m of the hole line or 40 m of its green.
    static func isNear(hazard: Hazard, path: [GeoPoint], green: Green?) -> Bool {
        guard let c = hazard.center else { return false }
        let pts = Polygon.openRing(hazard.outline) + [c]
        let proj = LocalProjection(origin: c)
        let line = path.map(proj.project)
        for p in pts {
            let v = proj.project(p)
            if distanceToPolyline(v, line) <= 55 { return true }
            if let g = green, Geo.distance(p, g.center) <= 40 { return true }
        }
        return false
    }

    static func distanceToPolyline(_ p: Vec2, _ line: [Vec2]) -> Double {
        guard let first = line.first else { return .infinity }
        guard line.count > 1 else { return (p - first).length }
        var best = Double.infinity
        for (a, b) in zip(line, line.dropFirst()) {
            let ab = b - a
            let len2 = ab.dot(ab)
            let t = len2 > 0 ? max(0, min(1, (p - a).dot(ab) / len2)) : 0
            best = min(best, (p - (a + ab * t)).length)
        }
        return best
    }

    static func line(of e: Element) -> [GeoPoint] {
        (e.geometry ?? []).compactMap { $0?.point }
    }

    /// Outer rings of a closed way or multipolygon relation.
    static func rings(of e: Element) -> [[GeoPoint]] {
        if e.type == "way" {
            let pts = line(of: e)
            return pts.count >= 3 ? [pts] : []
        }
        guard e.type == "relation", let members = e.members else { return [] }
        let outers = members.filter { $0.type == "way" && ($0.role ?? "outer") != "inner" }
            .map { ($0.geometry ?? []).compactMap { $0?.point } }
            .filter { $0.count >= 2 }
        return assembleRings(outers)
    }

    /// Joins way segments that share endpoints into closed rings (multipolygons are often split).
    static func assembleRings(_ segments: [[GeoPoint]]) -> [[GeoPoint]] {
        var pending = segments
        var rings: [[GeoPoint]] = []
        while var ring = pending.first {
            pending.removeFirst()
            var progressed = true
            while ring.first != ring.last && progressed {
                progressed = false
                for (i, seg) in pending.enumerated() {
                    guard let last = ring.last else { break }
                    if seg.first == last { ring += seg.dropFirst(); pending.remove(at: i); progressed = true; break }
                    if seg.last == last { ring += seg.reversed().dropFirst(); pending.remove(at: i); progressed = true; break }
                }
            }
            if ring.count >= 3 { rings.append(ring) }
        }
        return rings
    }

    static func leadingInt(_ s: String) -> Int? {
        Int(s.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber })
    }
}
