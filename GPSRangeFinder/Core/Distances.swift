import Foundation

public enum Polygon {
    /// Area centroid of a simple polygon (closed or open ring). Nil for degenerate input.
    public static func centroid(_ ring: [GeoPoint]) -> GeoPoint? {
        let pts = openRing(ring)
        guard pts.count >= 3, let origin = pts.first else { return nil }
        let proj = LocalProjection(origin: origin)
        let v = pts.map(proj.project)
        var area = 0.0, cx = 0.0, cy = 0.0
        for i in 0..<v.count {
            let a = v[i], b = v[(i + 1) % v.count]
            let c = a.cross(b)
            area += c; cx += (a.x + b.x) * c; cy += (a.y + b.y) * c
        }
        guard abs(area) > 1e-6 else { return nil }
        area *= 0.5
        return proj.unproject(Vec2(x: cx / (6 * area), y: cy / (6 * area)))
    }

    /// Even-odd point-in-polygon test in local meters.
    public static func contains(_ ring: [GeoPoint], _ p: GeoPoint) -> Bool {
        let pts = openRing(ring)
        guard pts.count >= 3 else { return false }
        let proj = LocalProjection(origin: p)
        let v = pts.map(proj.project)
        var inside = false
        var j = v.count - 1
        for i in 0..<v.count {
            let a = v[i], b = v[j]
            if (a.y > 0) != (b.y > 0), 0 < (b.x - a.x) * (0 - a.y) / (b.y - a.y) + a.x {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// A point guaranteed to be inside the polygon: the middle of the widest interior span of the
    /// horizontal line through `near`. Used when a concave polygon's centroid lies outside it.
    public static func interiorPoint(_ ring: [GeoPoint], near: GeoPoint) -> GeoPoint? {
        let pts = openRing(ring)
        guard pts.count >= 3 else { return nil }
        let proj = LocalProjection(origin: near)
        let v = pts.map(proj.project)
        var xs: [Double] = []
        for i in 0..<v.count {
            let a = v[i], b = v[(i + 1) % v.count]
            if (a.y > 0) != (b.y > 0) { xs.append(a.x + (0 - a.y) * (b.x - a.x) / (b.y - a.y)) }
        }
        xs.sort()
        var best: (mid: Double, width: Double)?
        var i = 0
        while i + 1 < xs.count {
            let w = xs[i + 1] - xs[i]
            let mid = (xs[i] + xs[i + 1]) / 2
            // Prefer the widest span; break ties by closeness to the centroid.
            if best == nil || w > best!.width + 0.01 || (abs(w - best!.width) <= 0.01 && abs(mid) < abs(best!.mid)) {
                best = (mid, w)
            }
            i += 2
        }
        return best.map { proj.unproject(Vec2(x: $0.mid, y: 0)) }
    }

    /// Drops the duplicated closing vertex OSM uses for closed ways.
    static func openRing(_ ring: [GeoPoint]) -> [GeoPoint] {
        if ring.count > 1, ring.first == ring.last { return Array(ring.dropLast()) }
        return ring
    }
}

/// Front / center / back distances to a green, in meters.
public struct GreenDistances: Hashable, Sendable {
    public var front: Double
    public var center: Double
    public var back: Double
    /// True when front/back came from the mapped outline rather than an estimate.
    public var isMeasured: Bool
}

public enum Distances {
    /// Typical green depth used when only a center is known (≈ 30 yards).
    public static let assumedGreenDepth: Double = 27

    /// Front/center/back along the player's line to the green center.
    ///
    /// Front is where that line first enters the green outline and back where it last leaves it —
    /// what a golfer means by "front" and "back", unlike nearest/farthest vertex which is wrong
    /// whenever the player is off to one side of an elongated green.
    public static func green(from player: GeoPoint, green: Green) -> GreenDistances {
        let center = Geo.distance(player, green.center)
        let ring = Polygon.openRing(green.outline)
        guard ring.count >= 3 else {
            let half = assumedGreenDepth / 2
            return GreenDistances(front: max(0, center - half), center: center, back: center + half, isMeasured: false)
        }

        let proj = LocalProjection(origin: player)
        let c = proj.project(green.center)
        let dir: Vec2
        if c.length > 0.5 {
            dir = c * (1 / c.length)
        } else {
            dir = Vec2(x: 0, y: 1) // standing on the center: any direction is fine
        }
        let v = ring.map(proj.project)

        var hits: [Double] = []
        for i in 0..<v.count {
            if let t = raySegment(dir: dir, a: v[i], b: v[(i + 1) % v.count]) { hits.append(t) }
        }

        let inside = Polygon.contains(ring, player)
        if inside {
            let back = hits.filter { $0 >= 0 }.max() ?? center
            return GreenDistances(front: 0, center: center, back: max(back, center), isMeasured: true)
        }

        let ahead = hits.filter { $0 >= 0 }
        if let front = ahead.min(), let back = ahead.max(), back > front {
            return GreenDistances(front: front, center: center, back: back, isMeasured: true)
        }

        // Ray missed (e.g. centroid of a crescent-shaped green lies outside it): fall back to the
        // extent of the outline projected on the line of play, which is still meaningful.
        let along = v.map { $0.dot(dir) }
        let front = max(0, along.min() ?? center)
        let back = max(front, along.max() ?? center)
        return GreenDistances(front: front, center: center, back: back, isMeasured: true)
    }

    /// Distance along a ray from the origin (unit `dir`) to segment a–b, or nil if no intersection.
    static func raySegment(dir: Vec2, a: Vec2, b: Vec2) -> Double? {
        let s = b - a
        let denom = dir.cross(s)
        guard abs(denom) > 1e-9 else { return nil } // parallel
        let t = a.cross(s) / denom        // along ray
        let u = a.cross(dir) / denom      // along segment
        guard u >= 0, u <= 1 else { return nil }
        return t
    }
}

/// A hazard as seen from the player's position.
public struct HazardDistance: Hashable, Identifiable, Sendable {
    public enum Side: String, Sendable { case left = "L", center = "C", right = "R" }
    public var id: String { hazard.id }
    public var hazard: Hazard
    /// Distance along the line of play to the near edge.
    public var reach: Double
    /// Distance along the line of play to clear the far edge.
    public var carry: Double
    public var side: Side
}

extension Distances {
    /// Hazards ahead of the player and near the line of play toward `target`, sorted by reach.
    ///
    /// - Parameter corridor: max lateral distance (m) from the line of play for a hazard to matter.
    public static func hazards(from player: GeoPoint, toward target: GeoPoint, hazards: [Hazard], corridor: Double = 45) -> [HazardDistance] {
        let proj = LocalProjection(origin: player)
        let t = proj.project(target)
        let targetDist = t.length
        guard targetDist > 1 else { return [] }
        let dir = t * (1 / targetDist)
        let normal = Vec2(x: dir.y, y: -dir.x) // points right of the line of play

        var result: [HazardDistance] = []
        for hz in hazards {
            let pts = Polygon.openRing(hz.outline).map(proj.project)
            guard !pts.isEmpty else { continue }
            let along = pts.map { $0.dot(dir) }
            let lateral = pts.map { $0.dot(normal) }
            guard let minA = along.min(), let maxA = along.max(),
                  let minL = lateral.min(), let maxL = lateral.max() else { continue }
            // Must be ahead of the player and not far past the target.
            guard maxA > 0, minA < targetDist + 20 else { continue }
            // Lateral gap between the hazard and the line (0 if it straddles the line).
            let gap = (minL <= 0 && maxL >= 0) ? 0 : min(abs(minL), abs(maxL))
            guard gap <= corridor else { continue }
            let side: HazardDistance.Side
            if minL <= 0 && maxL >= 0 { side = .center } else { side = maxL < 0 ? .left : .right }
            result.append(HazardDistance(hazard: hz, reach: max(0, minA), carry: maxA, side: side))
        }
        return result.sorted { $0.reach < $1.reach }
    }
}
