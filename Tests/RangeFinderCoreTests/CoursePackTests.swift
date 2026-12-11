import XCTest
@testable import RangeFinderCore

/// Tests against the real course packs bundled with the app (GPSRangeFinder/Resources).
final class CoursePackTests: XCTestCase {
    static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("GPSRangeFinder/Resources")

    func pack(_ name: String) throws -> CoursePack {
        let data = try Data(contentsOf: Self.resources.appendingPathComponent("coursepack-\(name).json"))
        return try JSONDecoder().decode(CoursePack.self, from: data)
    }

    // MARK: Esplanade at Azario

    func testAzarioScorecard() throws {
        let course = try pack("esplanade-at-azario").makeCourse()
        XCTAssertEqual(course.holes.map(\.number), Array(1...18))
        XCTAssertEqual(course.totalPar, 72)
        XCTAssertEqual(Set(course.holes.compactMap(\.handicap)), Set(1...18), "stroke index is a permutation of 1–18")
        XCTAssertEqual(course.teeNames, ["Black", "Blue", "White", "Red", "Green"])
        XCTAssertTrue(course.holes.allSatisfy { $0.yards?.count == 5 })
    }

    func testAzarioPreMappedHoles() throws {
        let course = try pack("esplanade-at-azario").makeCourse()
        let mapped = course.holes.filter { $0.green != nil }.map(\.number)
        XCTAssertEqual(mapped, [1, 2, 9, 13, 14, 15, 16, 18])
        XCTAssertEqual(course.spareGreens?.count, 10, "18 mapped greens − 8 assigned")
        XCTAssertGreaterThan(course.hazardPool?.count ?? 0, 50)
    }

    /// Curation check: each pre-mapped hole's tee boxes must sit at distances that match the
    /// scorecard yardages for that hole (straight line ≤ playing length, so allow doglegs).
    func testAzarioTeeDistancesMatchScorecard() throws {
        let course = try pack("esplanade-at-azario").makeCourse()
        for hole in course.holes where hole.green != nil {
            let green = try XCTUnwrap(hole.green)
            let card = try XCTUnwrap(hole.yards).map { Double($0) }
            let tees = try XCTUnwrap(hole.teeBoxes)
            XCTAssertGreaterThanOrEqual(tees.count, 4, "hole \(hole.number)")
            for t in tees {
                let yards = Geo.distance(t, green.center) / DistanceUnit.metersPerYard
                let nearest = card.map { abs($0 - yards) }.min()!
                XCTAssertLessThan(nearest, 45, "hole \(hole.number): tee at \(Int(yards)) yd matches no card yardage \(card)")
            }
            // Back tee straight-line length should be close to (not longer than) the Black card yardage.
            let back = (hole.lengthMeters ?? 0) / DistanceUnit.metersPerYard
            XCTAssertLessThanOrEqual(back, card[0] + 20, "hole \(hole.number)")
            XCTAssertGreaterThan(back, card[0] - 60, "hole \(hole.number)")
            // Par 3s are short, par 5s long.
            if hole.par == 5 { XCTAssertGreaterThan(back, 420) }
            if hole.par == 3 { XCTAssertLessThan(back, 260) }
        }
    }

    func testAzarioHazardsAttachedToMappedHoles() throws {
        let course = try pack("esplanade-at-azario").makeCourse()
        for hole in course.holes where hole.green != nil {
            XCTAssertFalse(hole.hazards.isEmpty, "hole \(hole.number) should have bunkers or water nearby")
        }
        XCTAssertTrue(course.holes.filter { $0.green == nil }.allSatisfy { $0.hazards.isEmpty })
    }

    func testFrontCenterBackOnRealGreen() throws {
        let course = try pack("esplanade-at-azario").makeCourse()
        let hole = try XCTUnwrap(course.hole(15))
        let d = Distances.green(from: try XCTUnwrap(hole.tee), green: try XCTUnwrap(hole.green))
        XCTAssertTrue(d.isMeasured)
        XCTAssertLessThan(d.front, d.center)
        XCTAssertLessThan(d.center, d.back)
        XCTAssertTrue((8...45).contains(d.back - d.front), "green depth \(d.back - d.front) m")
    }

    // MARK: In-round setup

    func testTapOnMappedGreenSnapsToItsOutline() throws {
        var course = try pack("esplanade-at-azario").makeCourse()
        let spare = try XCTUnwrap(course.spareGreens?.first)
        let edgeTap = Geo.destination(from: spare.center, bearing: 45, meters: 3)
        let g = try XCTUnwrap(course.assignGreen(hole: 3, at: edgeTap))
        XCTAssertEqual(g.id, spare.id)
        XCTAssertFalse(g.outline.isEmpty, "snapped greens give real front/back")
        XCTAssertEqual(course.spareGreens?.count, 9)
        XCTAssertEqual(course.hole(3)?.green?.id, spare.id)
        XCTAssertEqual(course.mappedHoleCount, 9)
    }

    func testTapNearGreenEdgeSnapsButFarTapDoesNot() throws {
        var course = try pack("esplanade-at-azario").makeCourse()
        let spare = try XCTUnwrap(course.spareGreens?.first)
        // 15 m outside the outline: within the snap radius.
        let far = spare.outline.max { Geo.distance($0, spare.center) < Geo.distance($1, spare.center) }!
        let justOutside = Geo.destination(from: far, bearing: Geo.bearing(spare.center, far), meters: 15)
        XCTAssertEqual(course.assignGreen(hole: 3, at: justOutside)?.id, spare.id)
        // Re-assigning hole 3 far from any green: center-only, and the mapped green returns to the pool.
        let nowhere = Geo.destination(from: course.center, bearing: 0, meters: 5_000)
        let g = try XCTUnwrap(course.assignGreen(hole: 3, at: nowhere))
        XCTAssertNil(g.id)
        XCTAssertTrue(g.outline.isEmpty)
        XCTAssertEqual(course.spareGreens?.count, 10)
    }

    func testRecordTeeBuildsHoleAndHazards() throws {
        var course = try pack("esplanade-at-azario").makeCourse()
        let spare = try XCTUnwrap(course.spareGreens?.first)
        course.assignGreen(hole: 3, at: spare.center)
        let tee = Geo.destination(from: spare.center, bearing: 200, meters: 330)
        XCTAssertFalse(course.recordTee(hole: 3, at: spare.center), "a 'tee' on the green is ignored")
        XCTAssertFalse(course.recordTee(hole: 3, at: Geo.destination(from: spare.center, bearing: 200, meters: 900)), "a 'tee' far from the hole is ignored")
        XCTAssertTrue(course.recordTee(hole: 3, at: tee))
        XCTAssertFalse(course.recordTee(hole: 3, at: Geo.destination(from: tee, bearing: 0, meters: 50)), "first tee wins")
        let hole = try XCTUnwrap(course.hole(3))
        XCTAssertEqual(hole.lengthMeters ?? 0, 330, accuracy: 1)
        XCTAssertEqual(hole.tee, tee)
        XCTAssertNotNil(hole.playingBearing)
    }

    func testClearGreenReturnsItToPool() throws {
        var course = try pack("esplanade-at-azario").makeCourse()
        let before = course.spareGreens?.count ?? 0
        course.clearGreen(hole: 1)
        XCTAssertNil(course.hole(1)?.green)
        XCTAssertNil(course.hole(1)?.greenCenter)
        XCTAssertEqual(course.spareGreens?.count, before + 1)
        XCTAssertFalse(course.hole(1)?.teeBoxes?.isEmpty ?? true, "tees are kept")
        // Tapping it again restores the full hole.
        course.assignGreen(hole: 1, at: try XCTUnwrap(course.spareGreens?.last?.center))
        XCTAssertNotNil(course.hole(1)?.lengthMeters)
    }

    func testAutoAdvanceFromForwardTee() throws {
        let course = try pack("esplanade-at-azario").makeCourse()
        let hole2 = try XCTUnwrap(course.hole(2))
        // The forward-most tee box of hole 2 (closest to its green), not the back tee.
        let forward = try XCTUnwrap(hole2.teeBoxes?.min { Geo.distance($0, hole2.green!.center) < Geo.distance($1, hole2.green!.center) })
        XCTAssertNotEqual(forward, hole2.tee)
        var tracker = HoleTracker()
        let t0 = Date(timeIntervalSince1970: 0)
        XCTAssertNil(tracker.update(player: forward, currentHole: 1, course: course, now: t0))
        XCTAssertEqual(tracker.update(player: forward, currentHole: 1, course: course, now: t0 + 7), 2)
        XCTAssertEqual(HoleTracker.initialHole(player: forward, course: course), 2)
    }

    func testAutoAdvanceAfterLeavingGreenWhenNextTeeIsUnknown() throws {
        // Hole 3's tee isn't mapped, so the next-tee rule can't fire after hole 2.
        let course = try pack("esplanade-at-azario").makeCourse()
        XCTAssertTrue(try XCTUnwrap(course.hole(3)).allTees.isEmpty)
        let green = try XCTUnwrap(course.hole(2)?.green)
        let away = Geo.destination(from: green.center, bearing: 90, meters: 80)
        let close = Geo.destination(from: green.center, bearing: 90, meters: 40)
        var tracker = HoleTracker()
        let t0 = Date(timeIntervalSince1970: 0)
        // Walking 80 m away without having been on the green: stays on hole 2 (still playing it).
        XCTAssertNil(tracker.update(player: away, currentHole: 2, course: course, now: t0))
        XCTAssertNil(tracker.update(player: away, currentHole: 2, course: course, now: t0 + 30))
        // Putt out, then step just off the green: still hole 2.
        XCTAssertNil(tracker.update(player: green.center, currentHole: 2, course: course, now: t0 + 60))
        XCTAssertNil(tracker.update(player: close, currentHole: 2, course: course, now: t0 + 90))
        // Walk on towards the next tee and stay there: hole 3.
        XCTAssertNil(tracker.update(player: away, currentHole: 2, course: course, now: t0 + 100))
        XCTAssertEqual(tracker.update(player: away, currentHole: 2, course: course, now: t0 + 107), 3)
        // A manual change forgets the green visit.
        var manual = HoleTracker()
        _ = manual.update(player: green.center, currentHole: 2, course: course, now: t0)
        manual.userSelectedHole(at: t0 + 1)
        XCTAssertNil(manual.update(player: away, currentHole: 2, course: course, now: t0 + 200))
        XCTAssertNil(manual.update(player: away, currentHole: 2, course: course, now: t0 + 210))
    }

    func testPackCourseRoundTripsThroughCache() throws {
        var course = try pack("esplanade-at-azario").makeCourse()
        course.assignGreen(hole: 4, at: try XCTUnwrap(course.spareGreens?.first?.center))
        let data = try JSONEncoder().encode(course)
        XCTAssertEqual(try JSONDecoder().decode(Course.self, from: data), course)
    }

    // MARK: Calusa

    func testCalusaScorecardOnly() throws {
        let course = try pack("calusa-country-club").makeCourse()
        XCTAssertEqual(course.holes.count, 18)
        XCTAssertEqual(course.totalPar, 72)
        XCTAssertEqual(course.holes.prefix(9).compactMap(\.par), [4, 4, 5, 5, 4, 3, 4, 3, 4])
        XCTAssertEqual(Set(course.holes.compactMap(\.handicap)), Set(1...18))
        XCTAssertEqual(course.mappedHoleCount, 0)
        XCTAssertEqual(course.teeNames?.count, 6)
        // Setting a green by hand works without any mapped greens.
        var c = course
        let g = c.assignGreen(hole: 1, at: Geo.destination(from: c.center, bearing: 90, meters: 200))
        XCTAssertNotNil(g)
        XCTAssertTrue(g?.outline.isEmpty ?? false)
        XCTAssertEqual(c.mappedHoleCount, 1)
    }

    func testOldCachedCourseJSONStillDecodes() throws {
        // A course cached by the previous app version has none of the new optional fields.
        let old = #"{"id":"way/1","name":"Old","center":{"latitude":1,"longitude":2},"holes":[{"number":1,"path":[],"hazards":[]}]}"#
        let c = try JSONDecoder().decode(Course.self, from: Data(old.utf8))
        XCTAssertNil(c.spareGreens)
        XCTAssertNil(c.hole(1)?.greenCenter)
    }
}
