import Foundation

/// Decides which hole the player is on, so the hole changes without a tap.
///
/// Rules (tuned to avoid false advances while putting next to the following tee):
/// - Advance to hole N+1 when the player is within `teeRadius` of its tee, is not on/next to
///   green N, and has stayed that way for `dwell` seconds.
/// - After a manual hole change, auto-advance is paused for `manualOverridePause` seconds.
public struct HoleTracker: Sendable {
    public var teeRadius: Double = 35
    public var greenExclusion: Double = 22
    public var dwell: TimeInterval = 6
    public var manualOverridePause: TimeInterval = 120

    private var candidate: Int?
    private var candidateSince: Date?
    private var pausedUntil: Date?

    public init() {}

    /// Call when the user changes hole by hand.
    public mutating func userSelectedHole(at now: Date) {
        pausedUntil = now.addingTimeInterval(manualOverridePause)
        candidate = nil; candidateSince = nil
    }

    /// Returns the hole number to switch to, or nil to stay.
    public mutating func update(player: GeoPoint, currentHole: Int, course: Course, now: Date) -> Int? {
        if let pausedUntil, now < pausedUntil { return nil }

        guard let idx = course.holes.firstIndex(where: { $0.number == currentHole }),
              idx + 1 < course.holes.count else { reset(); return nil }
        let current = course.holes[idx]
        let next = course.holes[idx + 1]

        guard next.allTees.contains(where: { Geo.distance(player, $0) <= teeRadius }) else { reset(); return nil }
        if let g = current.green {
            if Polygon.contains(g.outline, player) || Geo.distance(player, g.center) <= greenExclusion { reset(); return nil }
        } else if let gc = current.greenCenter, Geo.distance(player, gc) <= greenExclusion {
            reset(); return nil
        }

        if candidate != next.number { candidate = next.number; candidateSince = now; return nil }
        if let since = candidateSince, now.timeIntervalSince(since) >= dwell {
            reset()
            return next.number
        }
        return nil
    }

    private mutating func reset() { candidate = nil; candidateSince = nil }

    /// Best starting hole for a player who just started a round at `player`.
    public static func initialHole(player: GeoPoint?, course: Course) -> Int {
        let fallback = course.holes.first?.number ?? 1
        guard let player else { return fallback }
        // On a tee? Use it.
        let tees = course.holes.flatMap { h in h.allTees.map { (h.number, Geo.distance(player, $0)) } }
        if let onTee = tees.filter({ $0.1 <= 60 }).min(by: { $0.1 < $1.1 }) { return onTee.0 }
        // Out on a hole? Use the hole whose line is closest (within 80 m).
        let proj = LocalProjection(origin: player)
        let origin = Vec2(x: 0, y: 0)
        let near = course.holes.map { ($0.number, OSM.distanceToPolyline(origin, $0.path.map(proj.project))) }
            .filter { $0.1 <= 80 }
            .min { $0.1 < $1.1 }
        return near?.0 ?? fallback
    }
}
