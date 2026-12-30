import XCTest
@testable import ShotTracker

final class CourtCheckTests: XCTestCase {
    /// A level camera on the floor side, `height` ft up, `away` ft from the rim and `side` ft across.
    private func calibration(away: Double = 36, height: Double = 4, side: Double = 0,
                             change: (inout [CGPoint]) -> Void = { _ in }) -> Calibration {
        func view(_ x: Double, _ y: Double, up: Double = 0) -> CGPoint {
            CGPoint(x: 960 + 1420 * (x - side) / (away - y), y: 540 + 1420 * (height - up) / (away - y))
        }
        var points = CourtGeometry.paintCorners(.highSchool).map { view($0.x, $0.y) }
            + [view(-0.75, 0, up: 10), view(0.75, 0, up: 10)]
        change(&points)
        return Calibration(courtType: .highSchool, paint: Array(points.prefix(4)), rimLeft: points[4], rimRight: points[5])
    }

    func testRealViewsPass() {
        for away in [22.0, 28, 36, 45] {
            for height in [1.0, 4, 7] {
                for side in [-12.0, 0, 12] {
                    XCTAssertNil(calibration(away: away, height: height, side: side).problem, "\(away) \(height) \(side)")
                }
            }
        }
    }

    func testImpossibleCourtsAreRefused() {
        XCTAssertNotNil(calibration { $0.swapAt(0, 1) }.problem)  // crossed
        XCTAssertNotNil(calibration { $0.swapAt(0, 3); $0.swapAt(1, 2) }.problem)  // far and near swapped
        XCTAssertNotNil(calibration { $0[5] = CGPoint(x: $0[4].x + 6, y: $0[4].y) }.problem)  // stray second rim tap
        XCTAssertNotNil(calibration { $0[5] = CGPoint(x: 300, y: 900) }.problem)  // stray tap on the ground
        XCTAssertNotNil(calibration { for i in 0..<4 { $0[i].y -= 500 } }.problem)  // the key up in the air
        XCTAssertNotNil(calibration { $0[2] = $0[1] }.problem)
    }

    /// Close to the court, much of the three-point line is behind the phone.
    func testLinesBehindTheCameraAreNotDrawnInTheSky() throws {
        let close = calibration(away: 17)
        XCTAssertNil(close.problem)
        let toImage = try XCTUnwrap(close.toCourt?.inverse)
        let horizon = 540.0
        let old = CourtGeometry.threePointLine(.highSchool).compactMap(toImage.project)
        XCTAssertTrue(old.contains { $0.y < horizon })  // what used to be drawn
        let lines = close.outline
        XCTAssertFalse(lines.three.isEmpty)
        XCTAssertEqual(lines.key.count, 1)
        for p in (lines.three + lines.key + lines.circle).flatMap({ $0 }) { XCTAssertGreaterThan(p.y, horizon) }
    }

    func testStrayTouchesAreNotPoints() {
        let picture = CGRect(x: 60, y: 0, width: 700, height: 390), placed = [CGPoint(x: 200, y: 200)]
        func accepts(_ x: Double, _ y: Double, after seconds: Double = 2) -> Bool {
            TapFilter.accepts(CGPoint(x: x, y: y), placed: placed, sinceLast: seconds, picture: picture)
        }
        XCTAssertTrue(accepts(220, 200))
        XCTAssertFalse(accepts(400, 200, after: 0.1))  // second finger
        XCTAssertFalse(accepts(203, 201))  // same place again
        XCTAssertFalse(accepts(20, 200))  // black bar beside the picture
    }
}
