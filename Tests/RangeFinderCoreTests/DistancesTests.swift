import XCTest
@testable import RangeFinderCore

final class DistancesTests: XCTestCase {
    /// 20 m wide, 30 m deep green centered at (0, 350).
    let green = Green(outline: Frame.rect(x0: -10, y0: 335, x1: 10, y1: 365))

    func testCentroidOfRectangle() {
        XCTAssertEqual(Geo.distance(green.center, Frame.p(0, 350)), 0, accuracy: 0.01)
    }

    func testCentroidIsAreaWeightedNotVertexMean() {
        // Extra vertices bunched on one side must not drag the center.
        var ring = Frame.rect(x0: 0, y0: 0, x1: 20, y1: 20)
        ring.insert(contentsOf: (1...20).map { Frame.p(20, Double($0) * 0.9) }, at: 2)
        let c = Polygon.centroid(ring)!
        XCTAssertEqual(Geo.distance(c, Frame.p(10, 10)), 0, accuracy: 0.05)
    }

    func testStraightOnFrontCenterBack() {
        let d = Distances.green(from: Frame.p(0, 0), green: green)
        XCTAssertTrue(d.isMeasured)
        XCTAssertEqual(d.front, 335, accuracy: 0.1)
        XCTAssertEqual(d.center, 350, accuracy: 0.1)
        XCTAssertEqual(d.back, 365, accuracy: 0.1)
    }

    func testAngledApproachUsesLineOfPlayNotNearestVertex() {
        // Approaching a long, narrow green from the side: front/back should be across its width.
        let longGreen = Green(outline: Frame.rect(x0: -5, y0: 300, x1: 5, y1: 340))
        let player = Frame.p(-150, 320)
        let d = Distances.green(from: player, green: longGreen)
        XCTAssertEqual(d.center, 150, accuracy: 0.1)
        XCTAssertEqual(d.front, 145, accuracy: 0.1)
        XCTAssertEqual(d.back, 155, accuracy: 0.1)
    }

    func testOnTheGreen() {
        let d = Distances.green(from: Frame.p(0, 340), green: green)
        XCTAssertEqual(d.front, 0)
        XCTAssertEqual(d.center, 10, accuracy: 0.1)
        XCTAssertEqual(d.back, 25, accuracy: 0.1)
    }

    func testBehindTheGreen() {
        let d = Distances.green(from: Frame.p(0, 400), green: green)
        XCTAssertEqual(d.front, 35, accuracy: 0.1)
        XCTAssertEqual(d.center, 50, accuracy: 0.1)
        XCTAssertEqual(d.back, 65, accuracy: 0.1)
    }

    func testCenterOnlyGreenEstimatesDepth() {
        let d = Distances.green(from: Frame.p(0, 0), green: Green(center: Frame.p(0, 200)))
        XCTAssertFalse(d.isMeasured)
        XCTAssertEqual(d.center, 200, accuracy: 0.1)
        XCTAssertLessThan(d.front, d.center)
        XCTAssertGreaterThan(d.back, d.center)
    }

    func testCrescentGreenWhoseCentroidIsOutside() {
        // U-shaped green opening toward the player; centroid falls in the notch.
        let ring = [Frame.p(-20, 300), Frame.p(-10, 300), Frame.p(-10, 330), Frame.p(10, 330), Frame.p(10, 300),
                    Frame.p(20, 300), Frame.p(20, 340), Frame.p(-20, 340), Frame.p(-20, 300)]
        let g = Green(outline: ring)
        XCTAssertTrue(Polygon.contains(ring, g.center), "center must be on the putting surface")
        let d = Distances.green(from: Frame.p(0, 0), green: g)
        XCTAssertTrue(d.front.isFinite && d.back.isFinite)
        XCTAssertLessThanOrEqual(d.front, d.center + 0.01)
        XCTAssertGreaterThanOrEqual(d.back, d.center - 0.01)
        XCTAssertEqual(d.back, 340, accuracy: 1)
    }

    func testPointInPolygon() {
        XCTAssertTrue(Polygon.contains(green.outline, Frame.p(0, 350)))
        XCTAssertFalse(Polygon.contains(green.outline, Frame.p(0, 370)))
        XCTAssertFalse(Polygon.contains([], Frame.p(0, 0)))
    }

    func testHazardsReachCarryAndSide() {
        let hazards = [
            Hazard(id: "water", kind: .water, outline: Frame.rect(x0: -40, y0: 150, x1: 40, y1: 170)),
            Hazard(id: "left", kind: .bunker, outline: Frame.rect(x0: -30, y0: 320, x1: -15, y1: 335)),
            Hazard(id: "behind-me", kind: .bunker, outline: Frame.rect(x0: -10, y0: -50, x1: 10, y1: -30)),
            Hazard(id: "far-right", kind: .bunker, outline: Frame.rect(x0: 150, y0: 200, x1: 160, y1: 210)),
            Hazard(id: "past-green", kind: .bunker, outline: Frame.rect(x0: -10, y0: 450, x1: 10, y1: 460)),
        ]
        let r = Distances.hazards(from: Frame.p(0, 0), toward: Frame.p(0, 350), hazards: hazards)
        XCTAssertEqual(r.map(\.id), ["water", "left"])
        XCTAssertEqual(r[0].reach, 150, accuracy: 0.1)
        XCTAssertEqual(r[0].carry, 170, accuracy: 0.1)
        XCTAssertEqual(r[0].side, .center)
        XCTAssertEqual(r[1].side, .left)
        XCTAssertEqual(r[1].reach, 320, accuracy: 0.1)
    }

    func testHazardWhenStandingInIt() {
        let h = Hazard(id: "b", kind: .bunker, outline: Frame.rect(x0: -5, y0: -5, x1: 5, y1: 5))
        let r = Distances.hazards(from: Frame.p(0, 0), toward: Frame.p(0, 100), hazards: [h])
        XCTAssertEqual(r.first?.reach, 0)
        XCTAssertEqual(r.first?.carry ?? 0, 5, accuracy: 0.1)
    }

    func testHazardsWithDegenerateTarget() {
        let h = Hazard(id: "b", kind: .bunker, outline: Frame.rect(x0: -5, y0: 10, x1: 5, y1: 20))
        XCTAssertTrue(Distances.hazards(from: Frame.p(0, 0), toward: Frame.p(0, 0), hazards: [h]).isEmpty)
    }
}
