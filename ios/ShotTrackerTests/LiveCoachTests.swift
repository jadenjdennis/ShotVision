import SwiftData
import XCTest
@testable import ShotTracker

final class LiveCoachTests: XCTestCase {
    private let config = PipelineConfig.bundled()
    private func shot(_ i: Int, _ made: Bool, _ zone: Zone = .midrange, x: Double = 0, every: Double = 10) -> SavedShot {
        SavedShot(time: Double(i) * every, zone: zone, made: made, x: x, y: zone == .three ? 22 : 10)
    }

    /// Everything said over a session, with the number of shots taken at that moment.
    private func play(_ shots: [SavedShot]) -> [(after: Int, words: String)] {
        var judge = LiveJudge(settings: config.live_coach, insights: config.insights)
        return shots.indices.compactMap { i in
            judge.comment(on: Array(shots[...i]), at: shots[i].time + 1).map { (i + 1, $0) }
        }
    }

    func testStreaksAndColdRuns() {
        let hot = play((0..<7).map { shot($0, true) })
        XCTAssertEqual(hot.map(\.after), [3, 6])
        XCTAssertTrue(hot[0].words.hasPrefix("That's 3 in a row"))
        let cold = play((0..<6).map { shot($0, false, .three) })
        XCTAssertEqual(cold.map(\.after), [4])
        XCTAssertTrue(cold[0].words.contains("Step in"))
    }

    func testCommentsKeepTheirDistance() {
        // A long lively session: hot, cold and hurried stretches.
        let shots = (0..<120).map { i -> SavedShot in
            let x = Double(i % 7) * 4 - 12
            return shot(i, (i / 5) % 2 == 0, i % 3 == 0 ? .three : .midrange, x: x, every: 5)
        }
        var judge = LiveJudge(settings: config.live_coach, insights: config.insights), last = -Double.infinity, count = 0
        for i in shots.indices where judge.comment(on: Array(shots[...i]), at: shots[i].time) != nil {
            XCTAssertGreaterThanOrEqual(shots[i].time - last, config.live_coach.min_gap_s)
            (last, count) = (shots[i].time, count + 1)
        }
        XCTAssertGreaterThan(count, 3)
    }

    func testAnOrdinarySessionIsMostlyQuiet() {
        let said = play((0..<24).map { shot($0, $0 % 2 == 0) })
        XCTAssertTrue(said.isEmpty, "\(said)")
    }

    func testAWeakSpotAndFadingAreNamedWithRealCounts() {
        // Good midrange, then threes that go in now and then.
        let weak = play((0..<12).map { shot($0, $0 % 3 != 2) } + (12..<24).map { shot($0, $0 % 4 == 3, .three) })
        XCTAssertTrue(weak.contains { $0.words.contains("on threes from straight on") }, "\(weak)")
        let tired = play((0..<20).map { shot($0, $0 % 3 != 2) } + (20..<30).map { shot($0, $0 % 4 == 3) })
        XCTAssertTrue(tired.contains { $0.words.contains("of your last 10, after") }, "\(tired)")
    }

    func testAShotCountedTwiceSaysNothing() {
        var judge = LiveJudge(settings: config.live_coach, insights: config.insights)
        var shots = [shot(0, true), shot(1, true)]
        for i in shots.indices { XCTAssertNil(judge.comment(on: Array(shots[...i]), at: 10)) }
        shots += [SavedShot(time: 10.5, zone: .midrange, made: true)]  // same shot again
        XCTAssertNil(judge.comment(on: shots, at: 11))
    }

    /// What happens while it cannot speak still counts, or the next streak would be missed.
    func testItKeepsUpWhileMuted() {
        var judge = LiveJudge(settings: config.live_coach, insights: config.insights)
        let shots = [true, true, true, false, true, true, true].enumerated().map { shot($0, $1, every: 30) }
        var said: [Int] = []
        for i in shots.indices where judge.comment(on: Array(shots[...i]), at: shots[i].time, muted: i == 3) != nil { said.append(i) }
        XCTAssertEqual(said, [2, 6])
    }

    func testSpokenTotalsMatchTheScreen() {
        // Every fifth shot is counted twice.
        let shots = (0..<30).flatMap { i in
            [shot(i, i % 2 == 0)] + (i % 5 == 0 ? [SavedShot(time: Double(i) * 10 + 0.5, zone: .midrange, made: false)] : [])
        }
        let said = play(shots).first { $0.words.contains(" shots, ") }
        XCTAssertEqual(said.map { $0.words.hasPrefix("\($0.after) shots, \(shots.prefix($0.after).filter(\.made).count) makes") }, true)
        XCTAssertTrue(LiveJudge.facts(shots, insights: config.insights)[0].contains("of \(shots.count),"))
    }

    func testEveryCommentIsShort() {
        for seed in 0..<40 {
            var state = UInt64(seed + 1)
            let shots = (0..<80).map { i -> SavedShot in
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return shot(i, state >> 62 == 0 || (state >> 40) % 3 == 0, [.three, .midrange, .layup][Int((state >> 50) % 3)], x: Double((state >> 45) % 24) - 12)
            }
            for said in play(shots) { XCTAssertLessThanOrEqual(said.words.split(separator: " ").count, 18, said.words) }
        }
    }

    @MainActor
    func testQuestionsDuringASessionKnowTheSession() throws {
        let facts = LiveJudge.facts((0..<12).map { shot($0, $0 < 9) }, insights: config.insights)
        XCTAssertTrue(facts[0].contains("made 9 of 12, 75%"))
        XCTAssertTrue(facts.contains("They have missed their last 3 shots"))
        XCTAssertTrue(Coach.isPersonal("How am I doing so far?"))
        XCTAssertFalse(CoachGuard.inventsStats("You made 9 of 12 this session.", known: facts.joined(separator: "\n")))
        XCTAssertTrue(LiveJudge.facts([], insights: config.insights)[0].contains("no shots yet"))
    }

    @MainActor
    func testItOnlySpeaksWhenOn() throws {
        let container = try ModelContainer(for: ChatRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let mode = CoachMode(profile: PlayerProfile(sessions: [], settings: config.insights), config: config, context: container.mainContext)
        let shots = (0..<3).map { ShotEvent(releaseTime: Double($0) * 30, resolvedTime: 0, result: .make, confidence: 1, feet: nil) }
        mode.saw(shots, at: 60)
        XCTAssertNil(mode.caption)
        mode.turn(true)
        XCTAssertEqual(mode.caption?.hasPrefix("Coach mode is on"), true)
        mode.quiet()
        XCTAssertNil(mode.caption)
        XCTAssertFalse(mode.on)
    }
}
