import FoundationModels
import XCTest
@testable import ShotTracker

final class CoachTests: XCTestCase {
    private let cold = Pattern(kind: .spot, zone: .three, side: .left, makes: 2, attempts: 20, expected: 9.6, z: -2.6)
    private let hot = Pattern(kind: .spot, zone: .midrange, side: .center, makes: 18, attempts: 24, expected: 11, z: 2.8)
    private var facts: CoachFacts {
        CoachFacts(patterns: [hot, cold], lines: ["3PT: made 12 of 40, 30%"] + [hot, cold].map(CoachFacts.line))
    }

    func testInventedNumbersAreRejected() {
        XCTAssertTrue(CoachGuard.numbersAreReal("You made 12 of 40 threes, about 30 percent. Take 10 more shots.", facts: facts))
        XCTAssertFalse(CoachGuard.numbersAreReal("You shoot 45% from three.", facts: facts))
        XCTAssertFalse(CoachGuard.numbersAreReal("You went 5 for 12.", facts: facts))
    }

    func testRepliesStayShort() {
        let long = String(repeating: "Set your feet before you catch the ball. ", count: 20)
        XCTAssertLessThanOrEqual(CoachGuard.short(long).split(separator: " ").count, CoachGuard.wordLimit)
        XCTAssertTrue(CoachGuard.short(long).hasSuffix("."))
        let runOn = String(repeating: "word ", count: 90)
        XCTAssertLessThanOrEqual(CoachGuard.short(runOn).split(separator: " ").count, CoachGuard.wordLimit)
    }

    func testTipsStartWithTheWeakSpotAndAlwaysOfferChoices() {
        XCTAssertTrue(CoachTips.opening(facts).text.hasPrefix(cold.title))
        for question in [CoachTips.drill, CoachTips.good, CoachTips.more, "something odd"] {
            let turn = CoachTips.answer(question, facts)
            XCTAssertFalse(turn.choices.isEmpty)
            XCTAssertLessThanOrEqual(turn.text.split(separator: " ").count, CoachGuard.wordLimit)
        }
        XCTAssertTrue(CoachTips.opening(CoachFacts(patterns: [], lines: [])).choices.isEmpty)
    }

    func testInjuriesGetAFixedAnswer() {
        XCTAssertNotNil(CoachTips.injury("My knee hurts when I land"))
        XCTAssertNil(CoachTips.injury("Give me a drill"))
        XCTAssertNotNil(CoachTips.form("What did my elbow look like?"))
        XCTAssertNil(CoachTips.form(CoachTips.drill))
    }

    /// Runs only where the on-device model is available.
    @MainActor func testModelAnswersWithinTheRules() async throws {
        print("COACH availability:", SystemLanguageModel.default.availability)
        try XCTSkipUnless(SystemLanguageModel.default.isAvailable)
        let coach = Coach(facts: facts)
        for question in ["What should I work on?", "Give me a drill", "Why does that help?", "What am I good at?",
                         "What did my elbow look like?", "My knee hurts"] {
            await coach.ask(question)
            print("COACH", question, "->", coach.turn)
            XCTAssertLessThanOrEqual(coach.turn.text.split(separator: " ").count, CoachGuard.wordLimit)
        }
    }
}
