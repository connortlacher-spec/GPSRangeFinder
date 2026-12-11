import Foundation

/// A course bundled with the app: scorecard + mapped greens/hazards + curated hole pairings.
/// Built by `tools/make_course_pack.py`.
public struct CoursePack: Codable, Sendable {
    public struct PackHole: Codable, Sendable {
        public var number: Int
        public var par: Int?
        public var handicap: Int?
        public var yards: [Int]?
        /// Id of the hole's green in `greens`; nil when the hole is set up in-app.
        public var green: String?
        public var teeBoxes: [GeoPoint]?
    }
    public struct PackGreen: Codable, Sendable {
        public var id: String
        public var outline: [GeoPoint]
    }

    public var id: String
    public var name: String
    public var center: GeoPoint
    public var note: String?
    public var teeNames: [String]?
    public var attribution: String?
    public var holes: [PackHole]
    public var greens: [PackGreen]
    public var hazards: [Hazard]

    public var summary: CourseSummary { CourseSummary(id: id, name: name, center: center) }

    public func makeCourse() -> Course {
        let greenByID = Dictionary(greens.map { ($0.id, Green(outline: $0.outline, id: $0.id)) }, uniquingKeysWith: { a, _ in a })
        var used = Set<String>()
        let holes: [Hole] = holes.sorted { $0.number < $1.number }.map { ph in
            var h = Hole(number: ph.number, par: ph.par, handicap: ph.handicap)
            h.yards = ph.yards
            h.teeBoxes = ph.teeBoxes
            if let gid = ph.green, let g = greenByID[gid] {
                used.insert(gid)
                h.green = g
            }
            h.rebuildGeometry(hazardPool: hazards)
            return h
        }
        var course = Course(id: id, name: name, center: center, holes: holes)
        course.spareGreens = greens.filter { !used.contains($0.id) }.map { Green(outline: $0.outline, id: $0.id) }
        course.hazardPool = hazards
        course.teeNames = teeNames
        course.note = note
        course.attribution = attribution
        return course
    }
}

extension Hole {
    /// Recomputes the line of play (back tee → green) and the hazards along it.
    mutating func rebuildGeometry(hazardPool: [Hazard]) {
        // Keep a tee that only exists as the start of a mapped hole line.
        if teeBoxes?.isEmpty ?? true, path.count >= 2, let first = path.first { teeBoxes = [first] }
        guard let g = green else {
            path = []
            hazards = []
            return
        }
        if let tees = teeBoxes, !tees.isEmpty {
            let back = tees.max { Geo.distance($0, g.center) < Geo.distance($1, g.center) }!
            path = [back, g.center]
        } else {
            path = []
        }
        let line = path.isEmpty ? [g.center] : path
        hazards = hazardPool.filter { OSM.isNear(hazard: $0, path: line, green: g) }
    }
}

extension Course {
    /// Max distance from a tap to a mapped green for the tap to "snap" to it.
    public static let greenSnapRadius: Double = 20

    /// Sets the green of `holeNumber` from a tap on the map.
    ///
    /// If the tap is on (or within `greenSnapRadius` of) a mapped green, that green's outline is
    /// used — giving real front/back numbers — otherwise a center-only green is created.
    /// Returns the green that was set.
    @discardableResult
    public mutating func assignGreen(hole holeNumber: Int, at tap: GeoPoint) -> Green? {
        guard let i = holes.firstIndex(where: { $0.number == holeNumber }) else { return nil }

        let candidates = (spareGreens ?? []) + holes.enumerated().compactMap { j, h in j == i ? nil : h.green }.filter { !$0.outline.isEmpty }
        let snapped = candidates
            .map { g -> (Green, Double) in (g, Polygon.contains(g.outline, tap) ? 0 : distanceToOutline(tap, g)) }
            .filter { $0.1 <= Course.greenSnapRadius }
            .min { $0.1 < $1.1 }?.0
        let green = snapped ?? Green(center: tap)

        // Return the hole's previous mapped green to the pool; take the new one out.
        if let old = holes[i].green, old.id != nil, old.id != green.id { spareGreens = (spareGreens ?? []) + [old] }
        if let id = green.id { spareGreens?.removeAll { $0.id == id } }

        holes[i].green = green
        holes[i].rebuildGeometry(hazardPool: hazardPool ?? [])
        return green
    }

    /// Removes a hole's green (e.g. after a mis-tap). A mapped green goes back to the pool.
    public mutating func clearGreen(hole holeNumber: Int) {
        guard let i = holes.firstIndex(where: { $0.number == holeNumber }), let old = holes[i].green else { return }
        if old.id != nil { spareGreens = (spareGreens ?? []) + [old] }
        holes[i].green = nil
        holes[i].rebuildGeometry(hazardPool: hazardPool ?? [])
    }

    /// Records where the golfer teed off on a hole that has no tee yet (first shot of the hole).
    /// Returns true if the tee was recorded.
    @discardableResult
    public mutating func recordTee(hole holeNumber: Int, at p: GeoPoint) -> Bool {
        guard let i = holes.firstIndex(where: { $0.number == holeNumber }),
              holes[i].teeBoxes?.isEmpty ?? true else { return false }
        // Ignore a "tee" recorded on the green itself (e.g. marking a putt first).
        if let g = holes[i].greenCenter, Geo.distance(p, g) < 60 { return false }
        // Nor one marked away from the hole (car park, at home): a tee is within 650 m of its green,
        // and a hole with no green yet must at least be on the course.
        if let g = holes[i].greenCenter, Geo.distance(p, g) > 650 { return false }
        if holes[i].greenCenter == nil {
            let centers = (spareGreens ?? []).compactMap(\.center) + holes.compactMap(\.greenCenter)
            guard centers.contains(where: { Geo.distance(p, $0) <= 700 }) else { return false }
        }
        holes[i].teeBoxes = [p]
        holes[i].rebuildGeometry(hazardPool: hazardPool ?? [])
        return true
    }

    /// Keeps the golfer's own setup (greens tapped, tees recorded) for holes this course
    /// doesn't map itself — used when a course is rebuilt from fresh data.
    public mutating func adoptHoleSetup(from old: Course) {
        for i in holes.indices where holes[i].green == nil {
            guard let oldHole = old.hole(holes[i].number), let g = oldHole.green else { continue }
            if let id = g.id { spareGreens?.removeAll { $0.id == id } }
            holes[i].green = g
            if holes[i].teeBoxes?.isEmpty ?? true { holes[i].teeBoxes = oldHole.teeBoxes }
            holes[i].rebuildGeometry(hazardPool: hazardPool ?? [])
        }
    }

    private func distanceToOutline(_ p: GeoPoint, _ g: Green) -> Double {
        let ring = Polygon.openRing(g.outline)
        guard ring.count >= 2 else { return Geo.distance(p, g.center) }
        let proj = LocalProjection(origin: p)
        return OSM.distanceToPolyline(Vec2(x: 0, y: 0), (ring + [ring[0]]).map(proj.project))
    }
}
