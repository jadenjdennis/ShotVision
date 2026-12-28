import XCTest
@testable import ShotTracker

final class PatternTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Shot: Decodable { let time: Double; let zone: String; let made: Bool; let x, y: Double? }
        struct Found: Decodable { let kind, subject: String; let makes, attempts: Int; let expected, z: Double }
        struct Case: Decodable { let sessions: [[Shot]]; let patterns: [Found] }
        let cases: [Case]
    }

    func testMatchesPython() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "insights", withExtension: "json"))
        let fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
        XCTAssertFalse(fixtures.cases.isEmpty)
        for testCase in fixtures.cases {
            let sessions = testCase.sessions.map { $0.map {
                SavedShot(time: $0.time, zone: Zone(rawValue: $0.zone)!, made: $0.made, x: $0.x, y: $0.y)
            } }
            let got = Pattern.find(in: sessions, settings: PipelineConfig.bundled().insights)
            XCTAssertEqual(got.count, testCase.patterns.count)
            for (got, want) in zip(got, testCase.patterns) {
                XCTAssertEqual(got.kind.rawValue, want.kind)
                XCTAssertEqual([got.zone?.rawValue, got.side?.rawValue].compactMap { $0 }.joined(separator: " "),
                               want.subject)
                XCTAssertEqual(got.makes, want.makes)
                XCTAssertEqual(got.attempts, want.attempts)
                XCTAssertEqual(got.expected, want.expected, accuracy: 1e-6)
                XCTAssertEqual(got.z, want.z, accuracy: 1e-6)
            }
        }
    }

    func testNoShotsNoPatterns() {
        XCTAssertEqual(Pattern.find(in: [[]], settings: PipelineConfig.bundled().insights), [])
    }
}
