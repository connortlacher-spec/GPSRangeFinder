import XCTest
@testable import RangeFinderCore

final class OSMParserTests: XCTestCase {
    func testCourseListFiltersSortsAndNames() throws {
        let list = try OSM.parseCourseList(Fixtures.data("courses"), sortedFrom: GeoPoint(latitude: 40, longitude: -75))
        XCTAssertEqual(list.map(\.id), ["way/6", "way/1000", "node/7", "relation/5"])
        XCTAssertEqual(list.first?.name, "Close Club")
        XCTAssertEqual(list.last?.name, "Unnamed course")
        XCTAssertNotNil(list.first { $0.id == "way/1000" }?.bounds)
    }

    func testInvalidJSONThrows() {
        XCTAssertThrowsError(try OSM.parseCourseList(Data("nope".utf8))) { error in
            XCTAssertEqual(error as? OSM.ParseError, .invalidJSON)
        }
    }

    func testCourseWithoutHolesThrows() {
        let data = Data(#"{"elements":[]}"#.utf8)
        XCTAssertThrowsError(try OSM.parseCourse(data, summary: Fixtures.summary)) { error in
            XCTAssertEqual(error as? OSM.ParseError, .noHoles)
        }
    }

    func testParsesHolesAndDropsNeighbouringCourse() throws {
        let course = try Fixtures.course()
        XCTAssertEqual(course.holes.map(\.number), [1, 2])
        let h1 = try XCTUnwrap(course.hole(1))
        XCTAssertEqual(h1.par, 4, "the par-3 hole 1 from the neighbouring course must be filtered out")
        XCTAssertEqual(h1.handicap, 7)
        XCTAssertEqual(h1.lengthMeters ?? 0, 350, accuracy: 0.5)
        XCTAssertEqual(h1.playingBearing ?? -1, 0, accuracy: 0.1)
        XCTAssertNil(course.hole(2)?.par)
        XCTAssertEqual(course.totalPar, 4)
    }

    func testGreensMatchedIncludingSplitMultipolygon() throws {
        let course = try Fixtures.course()
        let g1 = try XCTUnwrap(course.hole(1)?.green)
        XCTAssertEqual(Geo.distance(g1.center, Frame.p(0, 350)), 0, accuracy: 0.2)
        let g2 = try XCTUnwrap(course.hole(2)?.green, "relation green assembled from two ways")
        XCTAssertEqual(Geo.distance(g2.center, Frame.p(230, 380)), 0, accuracy: 0.2)
        XCTAssertEqual(course.hole(2)?.playingBearing ?? -1, 90, accuracy: 0.2)
    }

    func testHazardsAssignedToNearbyHoles() throws {
        let course = try Fixtures.course()
        let ids1 = Set(course.hole(1)?.hazards.map(\.id) ?? [])
        XCTAssertTrue(ids1.contains("way/12#0"), "bunker by green 1")
        XCTAssertTrue(ids1.contains("way/13#0"), "water crossing hole 1")
        XCTAssertFalse(ids1.contains("way/14#0"), "far bunker belongs to no hole")
        XCTAssertEqual(course.hole(1)?.hazards.first { $0.id == "way/13#0" }?.kind, .water)
    }

    func testCourseRoundTripsThroughCodable() throws {
        let course = try Fixtures.course()
        let data = try JSONEncoder().encode(course)
        XCTAssertEqual(try JSONDecoder().decode(Course.self, from: data), course)
    }

    func testQueriesContainSelectorsAndEscapeName() {
        let q = OSM.courseFeaturesQuery(for: Fixtures.summary)
        XCTAssertTrue(q.contains("way(1000);"))
        XCTAssertTrue(q.contains("out geom;"))
        let n = OSM.nearbyCoursesQuery(around: Frame.origin, name: "St. Andrew's \"Old\"")
        XCTAssertTrue(n.contains(#"St\. Andrew's \"Old\""#))
        XCTAssertTrue(n.contains("out tags center bb;"))
        XCTAssertFalse(OSM.nearbyCoursesQuery(around: Frame.origin, name: "  ").contains("name"))
    }

    func testLeadingInt() {
        XCTAssertEqual(OSM.leadingInt(" 12a"), 12)
        XCTAssertNil(OSM.leadingInt("A"))
    }
}
