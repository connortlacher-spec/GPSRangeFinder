import XCTest
@testable import RangeFinderCore

final class GeoTests: XCTestCase {
    func testDistanceKnownValue() {
        // One degree of latitude ≈ 111.195 km on the mean sphere.
        let d = Geo.distance(GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 1, longitude: 0))
        XCTAssertEqual(d, 111_195, accuracy: 5)
    }

    func testDistanceIsSymmetricAndZeroForSamePoint() {
        let a = Frame.p(0, 0), b = Frame.p(120, 85)
        XCTAssertEqual(Geo.distance(a, b), Geo.distance(b, a), accuracy: 1e-9)
        XCTAssertEqual(Geo.distance(a, a), 0, accuracy: 1e-9)
    }

    func testGolfScaleDistanceMatchesLocalFrame() {
        XCTAssertEqual(Geo.distance(Frame.p(0, 0), Frame.p(0, 150)), 150, accuracy: 0.05)
        XCTAssertEqual(Geo.distance(Frame.p(0, 0), Frame.p(90, 120)), 150, accuracy: 0.05)
    }

    func testBearingCardinals() {
        let o = Frame.p(0, 0)
        XCTAssertEqual(Geo.bearing(o, Frame.p(0, 100)), 0, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(o, Frame.p(100, 0)), 90, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(o, Frame.p(0, -100)), 180, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(o, Frame.p(-100, 0)), 270, accuracy: 0.01)
    }

    func testDestinationRoundTrip() {
        let o = Frame.p(0, 0)
        let d = Geo.destination(from: o, bearing: 37, meters: 230)
        XCTAssertEqual(Geo.distance(o, d), 230, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(o, d), 37, accuracy: 0.01)
    }

    func testAntimeridian() {
        let a = GeoPoint(latitude: 0, longitude: 179.9995)
        let b = GeoPoint(latitude: 0, longitude: -179.9995)
        XCTAssertEqual(Geo.distance(a, b), 111.2, accuracy: 0.5)
        XCTAssertEqual(Geo.bearing(a, b), 90, accuracy: 0.01)
        let mid = Geo.center(of: [a, b])!
        XCTAssertEqual(abs(mid.longitude), 180, accuracy: 0.001)
        let dest = Geo.destination(from: a, bearing: 90, meters: 111.2)
        XCTAssertTrue(dest.isValid)
        XCTAssertLessThan(dest.longitude, 0)
    }

    func testAngleDifference() {
        XCTAssertEqual(Geo.angleDifference(350, 10), 20, accuracy: 1e-9)
        XCTAssertEqual(Geo.angleDifference(10, 350), -20, accuracy: 1e-9)
        XCTAssertEqual(Geo.normalize(-90), 270, accuracy: 1e-9)
    }

    func testValidity() {
        XCTAssertFalse(GeoPoint(latitude: .nan, longitude: 0).isValid)
        XCTAssertFalse(GeoPoint(latitude: 91, longitude: 0).isValid)
        XCTAssertTrue(GeoPoint(latitude: 40, longitude: -75).isValid)
    }

    func testUnits() {
        XCTAssertEqual(DistanceUnit.yards.format(137.16), "150")
        XCTAssertEqual(DistanceUnit.meters.format(137.16), "137")
        XCTAssertEqual(DistanceUnit.yards.format(nil), "—")
        XCTAssertEqual(DistanceUnit.yards.format(.nan), "—")
        XCTAssertEqual(DistanceUnit.yards.format(-1), "—")
    }

    func testBoundsPaddingAndContains() {
        let b = GeoBounds(points: [Frame.p(0, 0), Frame.p(100, 100)])!
        XCTAssertFalse(b.contains(Frame.p(-50, 50)))
        XCTAssertTrue(b.padded(meters: 60).contains(Frame.p(-50, 50)))
    }
}
