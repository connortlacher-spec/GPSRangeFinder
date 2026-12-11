import Foundation

public enum DistanceUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case yards, meters
    public var id: String { rawValue }

    public static let metersPerYard = 0.9144

    public func value(fromMeters m: Double) -> Double {
        self == .yards ? m / Self.metersPerYard : m
    }

    /// Whole-number distance, e.g. "152". Returns "—" for invalid input.
    public func format(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, meters >= 0 else { return "—" }
        return String(Int(value(fromMeters: meters).rounded()))
    }

    public var shortLabel: String { self == .yards ? "y" : "m" }
    public var spokenLabel: String { self == .yards ? "yards" : "meters" }
}

public struct HoleScore: Codable, Hashable, Sendable {
    public var strokes: Int?
    public var putts: Int?
    public init(strokes: Int? = nil, putts: Int? = nil) { self.strokes = strokes; self.putts = putts }
}

/// A shot measured with the "Mark" button: from where it was hit to where the next mark was made.
public struct Shot: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var hole: Int
    public var start: GeoPoint
    public var end: GeoPoint?
    public var date: Date

    public init(id: UUID = UUID(), hole: Int, start: GeoPoint, end: GeoPoint? = nil, date: Date) {
        self.id = id; self.hole = hole; self.start = start; self.end = end; self.date = date
    }

    public var distance: Double? { end.map { Geo.distance(start, $0) } }
}

/// Everything about a round in progress. Codable so it survives the app being killed mid-round.
public struct Round: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var courseID: String
    public var courseName: String
    public var startedAt: Date
    public var currentHole: Int
    public var scores: [Int: HoleScore]
    public var shots: [Shot]

    public init(id: UUID = UUID(), course: Course, startedAt: Date, startingHole: Int) {
        self.id = id
        self.courseID = course.id
        self.courseName = course.name
        self.startedAt = startedAt
        self.currentHole = startingHole
        self.scores = [:]
        self.shots = []
    }

    /// The shot currently "in the air": marked but not yet closed by a second mark.
    public var openShot: Shot? {
        guard let last = shots.last, last.end == nil, last.hole == currentHole else { return nil }
        return last
    }

    /// Marks the ball's position. Closes the open shot (if any) and starts a new one from here.
    public mutating func markShot(at p: GeoPoint, now: Date) {
        if let i = shots.indices.last, shots[i].end == nil {
            if shots[i].hole == currentHole { shots[i].end = p } else { shots.remove(at: i) }
        }
        shots.append(Shot(hole: currentHole, start: p, date: now))
    }

    public mutating func cancelOpenShot() {
        if let i = shots.indices.last, shots[i].end == nil { shots.remove(at: i) }
    }

    public var lastCompletedShot: Shot? { shots.last { $0.end != nil && $0.hole == currentHole } }

    // MARK: Scoring

    public mutating func setStrokes(_ n: Int?, hole: Int) {
        var s = scores[hole] ?? HoleScore()
        s.strokes = n.map { max(1, min(20, $0)) }
        if let st = s.strokes, let p = s.putts, p > st { s.putts = st }
        scores[hole] = s
    }

    public mutating func setPutts(_ n: Int?, hole: Int) {
        var s = scores[hole] ?? HoleScore()
        s.putts = n.map { max(0, min(10, $0)) }
        if let st = s.strokes, let p = s.putts, p > st { s.strokes = p }
        scores[hole] = s
    }

    public var totalStrokes: Int { scores.values.compactMap(\.strokes).reduce(0, +) }

    /// Score relative to par over the holes that have both a score and a par.
    public func toPar(course: Course) -> Int? {
        var played = false
        var diff = 0
        for h in course.holes {
            guard let st = scores[h.number]?.strokes, let par = h.par else { continue }
            played = true
            diff += st - par
        }
        return played ? diff : nil
    }

    public static func formatToPar(_ v: Int?) -> String {
        guard let v else { return "—" }
        return v == 0 ? "E" : (v > 0 ? "+\(v)" : "\(v)")
    }
}
