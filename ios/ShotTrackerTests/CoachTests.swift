import FoundationModels
import XCTest
@testable import ShotTracker

final class CoachTests: XCTestCase {
    private let settings = PipelineConfig.bundled().insights

    /// Makes spread evenly through the shots.
    private func shots(_ zone: Zone, _ x: Double, _ y: Double, _ makes: Int, of count: Int, from start: Double) -> [SavedShot] {
        (0..<count).map { SavedShot(time: start + Double($0) * 15, zone: zone,
                                    made: $0 * makes / count != ($0 + 1) * makes / count, x: x, y: y) }
    }

    /// Weak on threes taken well behind the high school line; good from the left midrange.
    private var player: PlayerProfile {
        PlayerProfile(sessions: [.init(court: .highSchool, shots:
            shots(.midrange, -11, 9, 11, of: 20, from: 0) + shots(.midrange, 11, 9, 8, of: 20, from: 400)
                + shots(.three, 0, 23, 6, of: 30, from: 800))], settings: settings)
    }

    func testSpotsAreRankedByPointsPerShot() {
        XCTAssertEqual(player.focus?.name, "threes from straight on")
        XCTAssertEqual(player.best?.name, "midrange from the left")
        XCTAssertEqual(player.focus?.points ?? 0, 0.6, accuracy: 0.001)
        XCTAssertEqual(player.focus?.feet, 23)
        XCTAssertEqual(player.feetBehindLine, 3)
    }

    func testAFewAttemptsDoNotTakeOver() {
        let profile = PlayerProfile(sessions: [.init(court: .highSchool, shots:
            shots(.midrange, -11, 9, 1, of: 6, from: 0) + shots(.midrange, 11, 9, 13, of: 60, from: 400)
                + shots(.midrange, 0, 13, 30, of: 50, from: 2000))], settings: settings)
        XCTAssertEqual(profile.focus?.name, "midrange from the right")
    }

    func testWorkoutUsesThePlayersOwnNumbers() throws {
        let turn = try XCTUnwrap(CoachTips.answer(CoachTips.workout, player))
        XCTAssertEqual(turn.steps.count, 3)
        XCTAssertTrue(turn.steps[0].title.contains("midrange from the left"))
        XCTAssertTrue(turn.steps[1].title.contains("threes from straight on"))
        XCTAssertTrue(turn.steps[1].detail.contains("Move in about 3 ft"))
        XCTAssertTrue(turn.steps[1].detail.contains("Goal: 2 of 6; you usually make 1"))
    }

    func testEveryAnswerIsShortAndLeadsSomewhere() throws {
        for question in [CoachTips.workout, CoachTips.why, CoachTips.good, CoachTips.progress, CoachTips.more] {
            let turn = try XCTUnwrap(CoachTips.answer(question, player), question)
            XCTAssertFalse(turn.choices.isEmpty)
            XCTAssertLessThanOrEqual(turn.text.split(separator: " ").count, CoachGuard.wordLimit, turn.text)
        }
        XCTAssertLessThanOrEqual(CoachTips.opening(player).text.split(separator: " ").count, CoachGuard.wordLimit)
        XCTAssertNil(CoachTips.answer("How should I split my week?", player))
        // The model once read "9 of 23" as "take 9 shots", so amounts come from the workout.
        XCTAssertEqual(CoachTips.answer("How many shots should I take from the right?", player)?.steps.count, 3)
    }

    func testNoShotsAndOneSpot() {
        XCTAssertTrue(CoachTips.opening(PlayerProfile(sessions: [], settings: settings)).choices.isEmpty)
        let one = PlayerProfile(sessions: [.init(court: .nba, shots: shots(.three, 0, 25, 3, of: 10, from: 0))], settings: settings)
        XCTAssertNil(one.focus)
        XCTAssertNotNil(CoachTips.answer(CoachTips.workout, one))
    }

    func testInventedNumbersAreRejected() {
        let facts = "threes: 7 of 33, 21%"
        XCTAssertTrue(CoachGuard.numbersAreReal("You made 7 of 33 threes.", allowed: facts))
        XCTAssertFalse(CoachGuard.numbersAreReal("Practice layups, 22 shots, rest after 10.", allowed: facts))
    }

    func testRepliesStayShort() {
        let long = String(repeating: "Take your next shot from the left side. ", count: 20)
        XCTAssertLessThanOrEqual(CoachGuard.short(long).split(separator: " ").count, CoachGuard.wordLimit)
        XCTAssertTrue(CoachGuard.short(long).hasSuffix("."))
    }

    func testInjuryAndFormGetFixedAnswers() {
        XCTAssertNotNil(CoachTips.injury("My knee hurts when I land"))
        XCTAssertNotNil(CoachTips.form("What did my elbow look like?", player))
        for choice in [CoachTips.workout, CoachTips.why, CoachTips.good, CoachTips.progress, CoachTips.more] {
            XCTAssertNil(CoachTips.injury(choice))
            XCTAssertNil(CoachTips.form(choice, player))
        }
    }

    func testFormCoachingUsesWhatWasMeasured() throws {
        XCTAssertTrue(try XCTUnwrap(CoachTips.form(CoachTips.myForm, player)).text.contains("haven't read"))
        func profile(missesBendLess less: Double) -> PlayerProfile {
            let shots = shots(.midrange, -11, 9, 11, of: 20, from: 0) + shots(.three, 0, 23, 6, of: 30, from: 800)
            return PlayerProfile(sessions: [.init(court: .highSchool, shots: shots.enumerated().map { i, shot in
                var shot = shot
                shot.knee = FormReading(value: 100 + Double(i * 7 % 9) + (shot.made ? 0 : less), gap: 2)
                shot.elbow = FormReading(value: 80 + Double(i * 5 % 9), gap: 2)
                return shot
            })], settings: settings)
        }
        let habit = profile(missesBendLess: 10)
        XCTAssertEqual(habit.form.first?.title, "You bend your knees less on misses")
        for (profile, words) in [(habit, "knees less on misses"), (profile(missesBendLess: 0), "nothing clearly separates")] {
            let turn = try XCTUnwrap(CoachTips.form(CoachTips.myForm, profile))
            XCTAssertTrue(turn.text.contains(words), turn.text)
            XCTAssertLessThanOrEqual(turn.text.split(separator: " ").count, CoachGuard.wordLimit, turn.text)
            XCTAssertTrue(CoachTips.opening(profile).choices.contains(CoachTips.myForm))
        }
        XCTAssertTrue(try XCTUnwrap(CoachTips.answer(CoachTips.workout, habit)).steps[1].detail.contains("Sit a little deeper"))
        XCTAssertTrue(try XCTUnwrap(CoachTips.form("How is my wrist?", habit)).text.contains("only read knee and elbow"))
    }

    func testSpeechIsSplitIntoSentences() {
        XCTAssertEqual(CoachVoice.sentences("You made 7 of 33. Stand 3 ft closer."),
                       ["You made 7 of 33.", "Stand 3 feet closer."])
    }
}
