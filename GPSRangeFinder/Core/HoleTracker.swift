import Foundation

/// Decides which hole the player is on, so the hole changes without a tap.
///
/// Two rules, either of which moves to hole N+1 once it has held for `dwell` seconds:
/// - **Next tee:** the player is within `teeRadius` of one of hole N+1's tees and not on/next to
///   green N (so putting beside the next tee doesn't advance).
/// - **Left the green:** the player has been on green N (within `greenVisitRadius` of its centre,
///   or inside its outline) and is now at least `greenLeaveDistance` from it. This covers holes
///   whose next tee isn't known yet.
/// After a manual hole change, auto-advance is paused for `manualOverridePause` seconds.
public struct HoleTracker: Sendable {
    public var teeRadius: Double = 35
    public var greenExclusion: Double = 22
    public var greenVisitRadius: Double = 25
    public var greenLeaveDistance: Double = 60
    public var dwell: TimeInterval = 6
    public var manualOverridePause: TimeInterval = 120

    private var candidate: Int?
    private var candidateSince: Date?
    private var pausedUntil: Date?
    /// The hole whose green the player has stood on.
    private var visitedGreenOf: Int?

    public init() {}

    /// Call when the user changes hole by hand.
    public mutating func userSelectedHole(at now: Date) {
        pausedUntil = now.addingTimeInterval(manualOverridePause)
        reset()
        visitedGreenOf = nil
    }

    /// Returns the hole number to switch to, or nil to stay.
    public mutating func update(player: GeoPoint, currentHole: Int, course: Course, now: Date) -> Int? {
        if let pausedUntil, now < pausedUntil { return nil }

        guard let idx = course.holes.firstIndex(where: { $0.number == currentHole }),
              idx + 1 < course.holes.count else { reset(); return nil }
        let current = course.holes[idx]
        let next = course.holes[idx + 1]

        var onOrBesideGreen = false
        var leftGreen = false
        if let gc = current.greenCenter {
            let d = Geo.distance(player, gc)
            let inside = current.green.map { Polygon.contains($0.outline, player) } ?? false
            onOrBesideGreen = inside || d <= greenExclusion
            if inside || d <= greenVisitRadius { visitedGreenOf = currentHole }
            leftGreen = visitedGreenOf == currentHole && !inside && d >= greenLeaveDistance
        }
        let atNextTee = !onOrBesideGreen && next.allTees.contains { Geo.distance(player, $0) <= teeRadius }

        guard atNextTee || leftGreen else { reset(); return nil }
        if candidate != next.number { candidate = next.number; candidateSince = now; return nil }
        if let since = candidateSince, now.timeIntervalSince(since) >= dwell {
            reset()
            visitedGreenOf = nil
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
