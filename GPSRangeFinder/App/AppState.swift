import SwiftUI
import Observation
import CoreLocation

/// Owns the round in progress and wires GPS updates into hole tracking.
@MainActor
@Observable
final class AppState {
    let location = LocationService()
    let courses = CourseService()

    // Settings (persisted in UserDefaults).
    var unit: DistanceUnit = .yards { didSet { defaults.set(unit.rawValue, forKey: "unit") } }
    var autoAdvance = true { didSet { defaults.set(autoAdvance, forKey: "autoAdvance") } }
    var keepScreenAwake = true { didSet { defaults.set(keepScreenAwake, forKey: "keepAwake"); updateIdleTimer() } }

    // Round state.
    private(set) var course: Course?
    var round: Round? { didSet { persistRound() } }
    /// Target placed by tapping the map (layup / any point). Cleared on hole change.
    var target: GeoPoint?
    /// Increments on every hole change so views can fire haptics / re-frame the map.
    private(set) var holeChangeCount = 0

    private var tracker = HoleTracker()
    private let defaults = UserDefaults.standard
    private let roundURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("current-round.json")

    init() {
        if let u = defaults.string(forKey: "unit").flatMap(DistanceUnit.init(rawValue:)) { unit = u }
        if defaults.object(forKey: "autoAdvance") != nil { autoAdvance = defaults.bool(forKey: "autoAdvance") }
        if defaults.object(forKey: "keepAwake") != nil { keepScreenAwake = defaults.bool(forKey: "keepAwake") }
        location.onUpdate = { [weak self] loc in self?.handle(loc) }
    }

    // MARK: Derived

    var currentHole: Hole? {
        guard let course, let n = round?.currentHole else { return nil }
        return course.hole(n)
    }

    var holeIndex: Int? {
        guard let course, let n = round?.currentHole else { return nil }
        return course.holes.firstIndex { $0.number == n }
    }

    var greenDistances: GreenDistances? {
        guard let player = location.point, let green = currentGreen else { return nil }
        return Distances.green(from: player, green: green)
    }

    /// Mapped green, or a center-only green derived from the hole line.
    var currentGreen: Green? {
        guard let hole = currentHole else { return nil }
        if let g = hole.green { return g }
        return hole.path.last.map(Green.init(center:))
    }

    var hazardDistances: [HazardDistance] {
        guard let player = location.point, let hole = currentHole, let g = currentGreen else { return [] }
        return Distances.hazards(from: player, toward: target ?? g.center, hazards: hole.hazards)
    }

    // MARK: Round lifecycle

    /// Restores a round that was in progress when the app was last closed.
    func restoreRound() async {
        guard round == nil,
              let data = try? Data(contentsOf: roundURL),
              let saved = try? JSONDecoder().decode(Round.self, from: data) else { return }
        // Rounds older than 12 hours are stale; drop them.
        guard Date().timeIntervalSince(saved.startedAt) < 12 * 3600,
              let c = await courses.cachedCourse(id: saved.courseID) else {
            try? FileManager.default.removeItem(at: roundURL)
            return
        }
        course = c
        round = saved
        location.start()
        updateIdleTimer()
    }

    func startRound(course c: Course) {
        course = c
        let start = HoleTracker.initialHole(player: location.point, course: c)
        round = Round(course: c, startedAt: Date(), startingHole: start)
        tracker = HoleTracker()
        target = nil
        holeChangeCount += 1
        location.start()
        updateIdleTimer()
    }

    /// Unmapped course: 18 empty holes; the golfer measures by tapping and can set greens by hand.
    func startFreePlay(_ summary: CourseSummary) async {
        let c = await courses.cachedCourse(id: summary.id) ?? Course(
            id: summary.id, name: summary.name, center: summary.center,
            holes: (1...18).map { Hole(number: $0) }
        )
        try? await courses.saveCourse(c)
        startRound(course: c)
    }

    func endRound() {
        round = nil
        course = nil
        target = nil
        location.stop()
        updateIdleTimer()
        try? FileManager.default.removeItem(at: roundURL)
    }

    func goToHole(_ number: Int, manual: Bool = true) {
        guard var r = round, r.currentHole != number, course?.hole(number) != nil else { return }
        r.currentHole = number
        round = r
        target = nil
        holeChangeCount += 1
        if manual { tracker.userSelectedHole(at: Date()) }
    }

    func nextHole() {
        guard let course, let i = holeIndex, i + 1 < course.holes.count else { return }
        goToHole(course.holes[i + 1].number)
    }

    func previousHole() {
        guard let course, let i = holeIndex, i > 0 else { return }
        goToHole(course.holes[i - 1].number)
    }

    // MARK: Shots & greens

    func markShot() {
        guard let p = location.point, let n = round?.currentHole else { return }
        // First shot on a hole with no known tee: remember where it was hit from, so the hole
        // gets a line of play, map orientation and auto-advance from now on.
        let firstShotOnHole = !(round?.shots.contains { $0.hole == n } ?? true)
        if firstShotOnHole, var c = course, c.recordTee(hole: n, at: p) {
            course = c
            Task { try? await courses.saveCourse(c) }
        }
        round?.markShot(at: p, now: Date())
    }

    func cancelShot() { round?.cancelOpenShot() }

    /// Sets the current hole's green from a tap: snaps to a mapped green outline when the tap is
    /// on or next to one, otherwise saves the tapped point as the green's center.
    func setGreen(at point: GeoPoint) {
        guard var c = course, let n = round?.currentHole else { return }
        c.assignGreen(hole: n, at: point)
        course = c
        target = nil
        holeChangeCount += 1 // re-frame the map on the new green
        Task { try? await courses.saveCourse(c) }
    }

    /// Clears the current hole's green (after a mis-tap, or if a pre-mapped green is wrong).
    func clearGreen() {
        guard var c = course, let n = round?.currentHole else { return }
        c.clearGreen(hole: n)
        course = c
        target = nil
        Task { try? await courses.saveCourse(c) }
    }

    /// True when the tapped target sits on a mapped green that could become this hole's green.
    var targetIsOnMappedGreen: Bool {
        guard let t = target, let c = course else { return false }
        return (c.spareGreens ?? []).contains { Polygon.contains($0.outline, t) }
    }

    func refreshCourseData() async throws {
        guard let c = course else { return }
        let summary = CourseSummary(id: c.id, name: c.name, center: c.center, bounds: GeoBounds(points: c.holes.flatMap(\.path)))
        let fresh = try await courses.course(for: summary, refresh: true)
        course = fresh
        if let n = round?.currentHole, fresh.hole(n) == nil, let first = fresh.holes.first { goToHole(first.number, manual: false) }
    }

    // MARK: Private

    private func handle(_ loc: CLLocation) {
        guard autoAdvance, let course, let r = round, let p = location.point, loc.horizontalAccuracy <= 25 else { return }
        if let next = tracker.update(player: p, currentHole: r.currentHole, course: course, now: Date()) {
            goToHole(next, manual: false)
        }
    }

    private func persistRound() {
        guard let round else { return }
        let url = roundURL
        if let data = try? JSONEncoder().encode(round) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = round != nil && keepScreenAwake
    }
}
