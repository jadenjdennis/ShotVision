import XCTest
@testable import ShotTracker

final class FormTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Read: Decodable { let value, gap: Double }
        struct Frame: Decodable { let t: Double; let joints: [String: [Double]] }
        struct Window: Decodable { let frames: [Frame]; let readings: [String: Read] }
        struct Shot: Decodable { let x, y: Double; let made: Bool; let knee, elbow: Read? }
        struct Found: Decodable { let kind, metric: String; let spot: [Double]?; let mine, others, t: Double; let shots: Int }
        struct Case: Decodable { let sessions: [[Shot]]; let patterns: [Found] }
        let windows: [Window]
        let cases: [Case]
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "form", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testReadingsMatchPython() throws {
        for window in try fixtures().windows {
            let frames = window.frames.map { (time: $0.t, joints: $0.joints.mapValues { SIMD3($0[0], $0[1], $0[2]) }) }
            let got = FormMeasure.read(frames, release: 1, hand: "right")
            for (got, name) in [(got.knee, "knee"), (got.elbow, "elbow")] {
                XCTAssertEqual(got == nil, window.readings[name] == nil)
                guard let got, let want = window.readings[name] else { continue }
                XCTAssertEqual(got.value, want.value, accuracy: 1e-6)
                XCTAssertEqual(got.gap, want.gap, accuracy: 1e-6)
            }
        }
    }

    func testPatternsMatchPython() throws {
        for testCase in try fixtures().cases {
            let sessions = testCase.sessions.map { $0.map {
                SavedShot(time: 0, zone: .midrange, made: $0.made, x: $0.x, y: $0.y,
                          knee: FormReading($0.knee?.value, $0.knee?.gap), elbow: FormReading($0.elbow?.value, $0.elbow?.gap))
            } }
            let got = FormPattern.find(in: sessions, settings: PipelineConfig.bundled().form)
            XCTAssertEqual(got.map(\.kind.rawValue), testCase.patterns.map(\.kind))
            for (got, want) in zip(got, testCase.patterns) {
                XCTAssertEqual(got.metric.rawValue, want.metric)
                XCTAssertEqual(got.spot.map { [$0.x!, $0.y!] }, want.spot)
                XCTAssertEqual(got.shots, want.shots)
                XCTAssertEqual(got.mine, want.mine, accuracy: 1e-6)
                XCTAssertEqual(got.others, want.others, accuracy: 1e-6)
                XCTAssertEqual(got.t, want.t, accuracy: 1e-6)
            }
        }
    }

    func testABystanderIsNotFollowed() {
        let player = Person(box: CGRect(x: 440, y: 100, width: 120, height: 320))
        let other = Person(box: CGRect(x: 840, y: 100, width: 120, height: 320))
        let frames = (0..<14).map { (time: Double($0) / 10, people: [other, player]) }
        XCTAssertEqual(FormVideo.follow(frames, feet: CGPoint(x: 500, y: 420), release: 1).map(\.box), Array(repeating: player.box, count: 14))
        XCTAssertTrue(FormVideo.follow(frames, feet: CGPoint(x: 3000, y: 420), release: 1).isEmpty)
    }
}
