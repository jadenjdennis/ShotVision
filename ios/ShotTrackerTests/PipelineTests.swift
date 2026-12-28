import CoreVideo
import SwiftData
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

    /// The key painted on grey, seen by a low camera 36 ft from the rim.
    private func drawnCourt() throws -> (buffer: CVPixelBuffer, view: (CGPoint) -> CGPoint, rim: [CGPoint]) {
        // A low camera 36 ft from the rim: court feet -> image pixels.
        let view: (CGPoint) -> CGPoint = { p in
            let depth = 36 - p.y
            return CGPoint(x: 960 + 1420 * p.x / depth, y: 540 + 1420 * 1.3 / depth)
        }
        let rim = [-0.75, 0.75].map { CGPoint(x: 960 + 1420 * $0 / 36, y: 540 - 1420 * 8.7 / 36) }
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 1920, 1080, kCVPixelFormatType_32BGRA, nil, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        memset(base, 80, stride * 1080)
        func dot(_ court: CGPoint) {
            let p = view(court)
            for dy in -1...1 {
                for dx in -1...1 {
                    let x = Int(p.x) + dx, y = Int(p.y) + dy
                    guard x >= 0, x < 1920, y >= 0, y < 1080 else { continue }
                    memset(base + y * stride + x * 4, 220, 4)
                }
            }
        }
        for i in 0...2000 {
            let s = Double(i) / 2000
            dot(CGPoint(x: -6, y: -0.25 + 14 * s))
            dot(CGPoint(x: 6, y: -0.25 + 14 * s))
            dot(CGPoint(x: -6 + 12 * s, y: 13.75))
            dot(CGPoint(x: 6 * cos(.pi * s), y: 13.75 + 6 * sin(.pi * s)))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return (buffer, view, rim)
    }

    func testFindsTheCourtWithoutTaps() throws {
        let (buffer, view, rim) = try drawnCourt()
        let snapper = LineSnapper(settings: PipelineConfig.bundled().snap, court: .highSchool)
        let found = try XCTUnwrap(snapper.find(buffer))
        let toCourt = try XCTUnwrap(Homography(from: found.court,
                                               to: CourtGeometry.paintCorners(.highSchool)))
        for spot in [CGPoint(x: 0, y: 13.75), CGPoint(x: 0, y: 19.75), CGPoint(x: 14, y: 14)] {
            let got = try XCTUnwrap(toCourt.project(view(spot)))
            XCTAssertEqual(got.x, spot.x, accuracy: 1.5)
            XCTAssertEqual(got.y, spot.y, accuracy: 1.5)
        }
        for (found, real) in zip(found.rim, rim) {
            XCTAssertEqual(found.x, real.x, accuracy: 25)
            XCTAssertEqual(found.y, real.y, accuracy: 25)
        }
    }

    func testSnapMovesNoisyTapsOntoThePaint() throws {
        let (buffer, view, rim) = try drawnCourt()

        let corners = [CGPoint(x: -6, y: -0.25), CGPoint(x: 6, y: -0.25),
                       CGPoint(x: 6, y: 13.75), CGPoint(x: -6, y: 13.75)].map(view)
        let offsets = [(7.0, -6.0), (-8, 5), (6, 7), (-7, -5)]
        let taps = zip(corners, offsets).map { CGPoint(x: $0.x + $1.0, y: $0.y + $1.1) }
        let snapper = LineSnapper(settings: PipelineConfig.bundled().snap, court: .highSchool)
        let result = try XCTUnwrap(snapper.snap(buffer, paint: taps, rim: rim))
        XCTAssertTrue(result.snapped)
        let toCourt = try XCTUnwrap(Homography(from: result.paint,
                                               to: CourtGeometry.paintCorners(.highSchool)))
        for spot in [CGPoint(x: 0, y: 13.75), CGPoint(x: 0, y: 19.75), CGPoint(x: 14, y: 14)] {
            let got = try XCTUnwrap(toCourt.project(view(spot)))
            XCTAssertEqual(got.x, spot.x, accuracy: 1.5)
            XCTAssertEqual(got.y, spot.y, accuracy: 1.5)
        }
    }

    func testSnapRefusesSpeckledGround() throws {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 1920, 1080, kCVPixelFormatType_32BGRA, nil, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var seed: UInt64 = 7
        for y in Swift.stride(from: 0, to: 1080, by: 2) {
            for x in Swift.stride(from: 0, to: 1920, by: 2) {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1
                let grey = Int32(60 + (seed >> 57))
                for dy in 0..<2 { memset(base + (y + dy) * stride + x * 4, grey, 8) }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let paint = [(723.0, 569.0), (1287, 569), (1456, 596), (554, 596)].map { CGPoint(x: $0.0, y: $0.1) }
        let rim = [CGPoint(x: 930, y: 197), CGPoint(x: 990, y: 197)]
        let snapper = LineSnapper(settings: PipelineConfig.bundled().snap, court: .highSchool)
        let result = try XCTUnwrap(snapper.snap(buffer, paint: paint, rim: rim))
        XCTAssertFalse(result.snapped)
    }

    func testWelcomeInsights() {
        func session(_ day: Double, makes: Int, misses: Int, zone: String = "midrange") -> Insights.Session {
            let shots = Array(repeating: (zone, "make"), count: makes)
                + Array(repeating: (zone, "miss"), count: misses)
            return Insights.Session(date: Date(timeIntervalSince1970: day * 86_400), shots: shots)
        }
        XCTAssertNil(Insights([]).last)
        XCTAssertNil(Insights([session(1, makes: 0, misses: 0)]).last)
        XCTAssertNil(Insights([session(1, makes: 1, misses: 1)]).change)
        XCTAssertNil(Insights([session(1, makes: 4, misses: 0)]).bestZone)  // too few to judge
        let insights = Insights([session(3, makes: 3, misses: 1, zone: "layup"),
                                 session(1, makes: 2, misses: 8), session(2, makes: 4, misses: 6),
                                 session(4, makes: 2, misses: 2, zone: "layup"),
                                 session(5, makes: 0, misses: 0)])
        XCTAssertEqual(insights.last?.percentage, 50)
        XCTAssertEqual(insights.trend, [20, 40, 75, 50])
        XCTAssertEqual(insights.change, 5)  // 50 against an average of 45
        XCTAssertEqual(insights.bestZone?.zone, .layup)
    }

    @MainActor
    func testCleanupKeepsSessionsWithShotsAndClearAllRemovesFiles() throws {
        let container = try ModelContainer(for: SessionRecord.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let empty = SessionRecord(courtType: .nba, calibration: Data(), videoFile: nil)
        let played = SessionRecord(courtType: .college, calibration: Data(), videoFile: nil)
        context.insert(empty)
        context.insert(played)
        played.shots = [ShotRecord(ShotEvent(releaseTime: 1, resolvedTime: 2, result: .miss,
                                             confidence: 1, feet: nil))]
        try context.save()
        Cleanup.removeEmptySessions(context)
        var left = try context.fetch(FetchDescriptor<SessionRecord>())
        XCTAssertEqual(left.map(\.courtType), [CourtType.college.rawValue])

        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["session_a.mov", "session_a.shots.csv", "notes.txt"] {
            try Data().write(to: folder.appending(path: name))
        }
        Cleanup.removeAll(context, folder: folder)
        left = try context.fetch(FetchDescriptor<SessionRecord>())
        XCTAssertTrue(left.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path()), ["notes.txt"])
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
