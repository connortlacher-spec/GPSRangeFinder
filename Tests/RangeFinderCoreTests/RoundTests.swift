import XCTest
@testable import RangeFinderCore

final class HoleTrackerTests: XCTestCase {
    var course: Course!
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    override func setUpWithError() throws { course = try Fixtures.course() }

    func testAdvancesAfterDwellOnNextTee() {
        var tracker = HoleTracker()
        let onTee2 = Frame.p(35, 382)
        XCTAssertNil(tracker.update(player: onTee2, currentHole: 1, course: course, now: t0))
        XCTAssertNil(tracker.update(player: onTee2, currentHole: 1, course: course, now: t0 + 3))
        XCTAssertEqual(tracker.update(player: onTee2, currentHole: 1, course: course, now: t0 + 7), 2)
    }

    func testDoesNotAdvanceWhilePuttingNearNextTee() {
        var tracker = HoleTracker()
        // On green 1 edge, within 35 m of tee 2.
        let onGreen = Frame.p(8, 362)
        for s in stride(from: 0.0, through: 30, by: 3) {
            XCTAssertNil(tracker.update(player: onGreen, currentHole: 1, course: course, now: t0 + s))
        }
    }

    func testWalkingThroughTeeQuicklyDoesNotAdvance() {
        var tracker = HoleTracker()
        XCTAssertNil(tracker.update(player: Frame.p(35, 382), currentHole: 1, course: course, now: t0))
        XCTAssertNil(tracker.update(player: Frame.p(0, 200), currentHole: 1, course: course, now: t0 + 4))
        XCTAssertNil(tracker.update(player: Frame.p(35, 382), currentHole: 1, course: course, now: t0 + 8))
    }

    func testManualChangePausesAutoAdvance() {
        var tracker = HoleTracker()
        tracker.userSelectedHole(at: t0)
        let onTee2 = Frame.p(35, 382)
        for s in stride(from: 0.0, through: 60, by: 5) {
            XCTAssertNil(tracker.update(player: onTee2, currentHole: 1, course: course, now: t0 + s))
        }
        _ = tracker.update(player: onTee2, currentHole: 1, course: course, now: t0 + 121)
        XCTAssertEqual(tracker.update(player: onTee2, currentHole: 1, course: course, now: t0 + 128), 2)
    }

    func testLastHoleNeverAdvances() {
        var tracker = HoleTracker()
        XCTAssertNil(tracker.update(player: Frame.p(0, 0), currentHole: 2, course: course, now: t0))
        XCTAssertNil(tracker.update(player: Frame.p(0, 0), currentHole: 2, course: course, now: t0 + 60))
    }

    func testInitialHole() {
        XCTAssertEqual(HoleTracker.initialHole(player: nil, course: course), 1)
        XCTAssertEqual(HoleTracker.initialHole(player: Frame.p(40, 375), course: course), 2, "on tee 2")
        XCTAssertEqual(HoleTracker.initialHole(player: Frame.p(150, 400), course: course), 2, "on hole 2 fairway")
        XCTAssertEqual(HoleTracker.initialHole(player: Frame.p(5, 120), course: course), 1, "on hole 1 fairway")
        XCTAssertEqual(HoleTracker.initialHole(player: Frame.p(-2000, 0), course: course), 1, "far away")
    }
}

final class RoundTests: XCTestCase {
    var course: Course!
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    override func setUpWithError() throws { course = try Fixtures.course() }

    func testShotMarking() {
        var round = Round(course: course, startedAt: t0, startingHole: 1)
        XCTAssertNil(round.openShot)
        round.markShot(at: Frame.p(0, 0), now: t0)
        XCTAssertNotNil(round.openShot)
        round.markShot(at: Frame.p(0, 230), now: t0 + 60)
        XCTAssertEqual(round.lastCompletedShot?.distance ?? 0, 230, accuracy: 0.1)
        XCTAssertEqual(round.shots.count, 2)
        round.cancelOpenShot()
        XCTAssertNil(round.openShot)
        XCTAssertEqual(round.shots.count, 1)
    }

    func testOpenShotDiscardedWhenHoleChanges() {
        var round = Round(course: course, startedAt: t0, startingHole: 1)
        round.markShot(at: Frame.p(0, 0), now: t0)
        round.currentHole = 2
        XCTAssertNil(round.openShot)
        round.markShot(at: Frame.p(30, 380), now: t0 + 600)
        XCTAssertEqual(round.shots.count, 1)
        XCTAssertEqual(round.shots.first?.hole, 2)
    }

    func testScoringClampsAndKeepsPuttsConsistent() {
        var round = Round(course: course, startedAt: t0, startingHole: 1)
        XCTAssertNil(round.toPar(course: course))
        round.setStrokes(5, hole: 1)
        round.setPutts(7, hole: 1)
        XCTAssertEqual(round.scores[1]?.strokes, 7, "putts can't exceed strokes")
        round.setStrokes(3, hole: 1)
        XCTAssertEqual(round.scores[1]?.putts, 3)
        round.setStrokes(0, hole: 1)
        XCTAssertEqual(round.scores[1]?.strokes, 1)
        round.setStrokes(4, hole: 1)
        round.setStrokes(5, hole: 2) // hole 2 has no par → not counted in to-par
        XCTAssertEqual(round.totalStrokes, 9)
        XCTAssertEqual(round.toPar(course: course), 0)
        XCTAssertEqual(Round.formatToPar(0), "E")
        XCTAssertEqual(Round.formatToPar(3), "+3")
        XCTAssertEqual(Round.formatToPar(-2), "-2")
        XCTAssertEqual(Round.formatToPar(nil), "—")
    }

    func testRoundCodableRoundTrip() throws {
        var round = Round(course: course, startedAt: t0, startingHole: 1)
        round.setStrokes(4, hole: 1)
        round.markShot(at: Frame.p(0, 0), now: t0)
        let data = try JSONEncoder().encode(round)
        XCTAssertEqual(try JSONDecoder().decode(Round.self, from: data), round)
    }
}
