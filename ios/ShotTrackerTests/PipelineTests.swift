import CoreVideo
import XCTest
@testable import ShotTracker

final class PipelineTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Frame: Decodable { let t: Double; let ball: [Double]? }
        struct Shot: Decodable {
            let release, confidence: Double
            let result, zone: String
            let court: [Double]
        }
        struct Case: Decodable { let name: String; let frames: [Frame]; let shots: [Shot] }
        struct Shooter: Decodable { let box: [Double]; let hands, ankles: [[Double]] }
        let court_type: CourtType
        let paint: [[Double]]
        let rim_left, rim_right: [Double]
        let shooter: Shooter
        let cases: [Case]
    }

    private func point(_ p: [Double]) -> CGPoint { CGPoint(x: p[0], y: p[1]) }

    func testMatchesPythonOnEveryFixture() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "parity", withExtension: "json"))
        let fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
        let calibration = Calibration(courtType: fixtures.court_type, paint: fixtures.paint.map(point),
                                      rimLeft: point(fixtures.rim_left), rimRight: point(fixtures.rim_right))
        let box = fixtures.shooter.box
        let person = Person(box: CGRect(x: box[0], y: box[1], width: box[2] - box[0], height: box[3] - box[1]),
                            hands: fixtures.shooter.hands.map(point), ankles: fixtures.shooter.ankles.map(point))
        XCTAssertFalse(fixtures.cases.isEmpty)
        for testCase in fixtures.cases {
            var pipeline = try XCTUnwrap(ShotPipeline(config: .bundled(), calibration: calibration))
            var shots: [ShotEvent] = []
            for frame in testCase.frames {
                let detections = frame.ball.map { [Detection(position: point($0), radius: 12, confidence: 0.9)] } ?? []
                if let shot = pipeline.process(time: frame.t, detections: detections, people: [person]).shot {
                    shots.append(shot)
                }
            }
            XCTAssertEqual(shots.count, testCase.shots.count, testCase.name)
            for (got, want) in zip(shots, testCase.shots) {
                XCTAssertEqual(got.result.rawValue, want.result, testCase.name)
                XCTAssertEqual(got.zone.rawValue, want.zone, testCase.name)
                XCTAssertEqual(got.releaseTime, want.release, accuracy: 1e-6, testCase.name)
                XCTAssertEqual(got.confidence, want.confidence, accuracy: 0.002, testCase.name)
                XCTAssertEqual(got.courtPoint?.x ?? .nan, want.court[0], accuracy: 0.01, testCase.name)
                XCTAssertEqual(got.courtPoint?.y ?? .nan, want.court[1], accuracy: 0.01, testCase.name)
            }
        }
    }

    func testZonesAndHomography() throws {
        XCTAssertEqual(CourtGeometry.zone(.nba, CGPoint(x: 22.5, y: 0), layupRadius: 6), .three)
        XCTAssertEqual(CourtGeometry.zone(.highSchool, CGPoint(x: 0, y: 19.5), layupRadius: 6), .midrange)
        let image = [CGPoint(x: 300, y: 560), CGPoint(x: 700, y: 560), CGPoint(x: 640, y: 420), CGPoint(x: 360, y: 420)]
        let h = try XCTUnwrap(Homography(from: image, to: CourtGeometry.paintCorners(.college)))
        let back = try XCTUnwrap(h.inverse?.project(try XCTUnwrap(h.project(image[2]))))
        XCTAssertEqual(back.x, 640, accuracy: 1e-6)
        XCTAssertEqual(back.y, 420, accuracy: 1e-6)
        XCTAssertNil(Homography(from: [.zero, .init(x: 1, y: 1), .init(x: 2, y: 2), .init(x: 3, y: 3)],
                                to: CourtGeometry.paintCorners(.nba)))
    }

    func testColorDetectorFindsAMovingOrangeBall() throws {
        let detector = ColorMotionDetector(settings: PipelineConfig.bundled().detector, rimWidth: 80)
        XCTAssertTrue(detector.detect(try frame(ball: CGPoint(x: 200, y: 300))).isEmpty)  // needs motion
        let found = detector.detect(try frame(ball: CGPoint(x: 320, y: 240)))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.position.x ?? 0, 320, accuracy: 3)
        XCTAssertEqual(found.first?.position.y ?? 0, 240, accuracy: 3)
    }

    func testBumpShiftFollowsANudgedPicture() throws {
        let rim = Rim(left: CGPoint(x: 290, y: 200), right: CGPoint(x: 350, y: 200))
        // The watched patch sits above the rim; a blob there gives it something to match.
        let reference = try frame(ball: CGPoint(x: 310, y: 140))
        let bump = try XCTUnwrap(BumpDetector(settings: PipelineConfig.bundled().bump,
                                              rim: rim, buffer: reference))
        XCTAssertEqual(bump.shift(of: reference), .zero)
        let nudged = try frame(ball: CGPoint(x: 322, y: 132))
        let offset = try XCTUnwrap(bump.shift(of: nudged))
        XCTAssertEqual(offset.dx, 12, accuracy: 4)
        XCTAssertEqual(offset.dy, -8, accuracy: 4)
    }

    func testStatsAndCsv() {
        let stats = Stats([("3pt", "make"), ("3pt", "miss"), ("layup", "make")], zone: .three)
        XCTAssertEqual([stats.attempts, stats.makes, stats.percentage ?? -1], [2, 1, 50])
        var shot = ShotEvent(releaseTime: 1.5, resolvedTime: 2, result: .make, confidence: 0.9, feet: nil)
        shot.zone = .midrange
        XCTAssertEqual(SessionFiles.csv([shot]).split(separator: "\n").last, "1.500,midrange,make,0.9,,,0")
    }

    private func frame(ball: CGPoint) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 480, kCVPixelFormatType_32BGRA, nil, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<480 {
            for x in 0..<640 {
                let inside = hypot(Double(x) - ball.x, Double(y) - ball.y) <= 14
                let p = base + y * stride + x * 4
                (p[0], p[1], p[2], p[3]) = inside ? (30, 110, 230, 255) : (90, 90, 90, 255)
            }
        }
        return buffer
    }
}
