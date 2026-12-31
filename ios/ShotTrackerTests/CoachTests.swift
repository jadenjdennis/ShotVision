import FoundationModels
import SwiftData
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
            XCTAssertLessThanOrEqual(turn.text.split(separator: " ").count, 45, turn.text)
        }
        XCTAssertLessThanOrEqual(CoachTips.opening(player).text.split(separator: " ").count, 45)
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

    func testOnlyInventedShootingFiguresAreRemoved() {
        let facts = "threes: made 7 of 33, 21%, worth 0.6 points per shot"
        for fine in ["You made 7 of 33 threes, which is 21%.", "Do 3 sets of 10 from each spot.", "Aim to make 7 of 10.",
                     "The rim is 10 feet high.", "Good NBA shooters hit about 38% of threes.", "Bend your knees about 45 degrees.",
                     "Take 25 shots a day and your legs will adapt."] {
            XCTAssertFalse(CoachGuard.inventsStats(fine, known: facts), fine)
        }
        for made in ["You made 9 of 33 threes.", "You're shooting 45% from deep.", "Your layups are at 80 percent.",
                     "You hit 12 last time.", "Your threes bring 1.4 points per shot."] {
            XCTAssertTrue(CoachGuard.inventsStats(made, known: facts), made)
        }
        XCTAssertEqual(CoachGuard.withoutInventedStats("You shot 50% today. Keep your elbow in.", known: facts), "Keep your elbow in.")
    }

    func testAFigureMustBelongToTheSpotItIsGivenFor() {
        let facts = "midrange from the left: made 11 of 20, 55%\nmidrange from the right: made 8 of 20, 40%"
        XCTAssertFalse(CoachGuard.inventsStats("You made 8 of 20 midrange from the right.", known: facts))
        XCTAssertTrue(CoachGuard.inventsStats("Your best is midrange from the left, 8 of 20.", known: facts))
    }

    func testOnlyWhatFitsTheQuestionIsPutInFrontOfTheModel() {
        XCTAssertTrue(CoachNotes.patternsCompile)
        XCTAssertTrue(CoachNotes.matching("What is a pick and roll?").first?.contains("teammate") == true)
        XCTAssertTrue(CoachNotes.matching("Explain the 3 second rule").contains { $0.hasPrefix("Three-second") })
        XCTAssertLessThanOrEqual(CoachNotes.matching("left short long elbow threes dribble pass jump").count, 3)
        for mine in ["How am I doing on threes?", "What should I work on?", "What percentage do I shoot from the corner?",
                     "Why is my shot off?", "Should I shoot more midrange?"] {
            XCTAssertTrue(Coach.isPersonal(mine) || CoachTips.isAboutPractice(mine), mine)
        }
        for other in ["What is a pick and roll?", "Explain the 3 second rule", "How can I jump higher?", "Who is the goat?"] {
            XCTAssertFalse(Coach.isPersonal(other), other)
        }
    }

    private actor FakeBrain: CoachBrain {
        var replies: [String]
        private(set) var seen: [(question: String, instructions: String, history: [CoachMessage])] = []
        init(_ replies: [String]) { self.replies = replies }
        func reply(to question: String, instructions: String, history: [CoachMessage]) async throws -> String {
            seen.append((question, instructions, history))
            guard !replies.isEmpty else { throw CocoaError(.featureUnsupported) }
            return replies.removeFirst()
        }
    }

    @MainActor
    func testTypedQuestionsGoToTheModelAndSuggestionsDoNot() async {
        let brain = FakeBrain(["Flick your wrist.", "Do 3 sets of 10."])
        let coach = Coach(profile: player, brain: brain, brainProblem: { nil })
        // Each of these used to get a fixed answer because of one word in it.
        await coach.ask("What drill fixes my elbow and form?")
        XCTAssertEqual(coach.latest?.text, "Flick your wrist.")
        await coach.ask("Which drill is that?")
        XCTAssertEqual(coach.latest?.text, "Do 3 sets of 10.")
        await coach.ask(CoachTips.workout, suggested: true)
        XCTAssertEqual(coach.latest?.steps.count, 3)
        let seen = await brain.seen
        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(seen[1].history.map(\.text), ["What drill fixes my elbow and form?", "Flick your wrist."])
        XCTAssertTrue(seen[0].instructions.contains("6 of 30"))
        XCTAssertFalse(seen[1].instructions.contains("6 of 30"))
    }

    @MainActor
    func testInventedStatsAreRetriedAndFailuresAreSaid() async {
        let brain = FakeBrain(["You made 90% of them.", "You made 6 of 30 threes from straight on."])
        let coach = Coach(profile: player, brain: brain, brainProblem: { nil })
        await coach.ask("How are my threes?")
        XCTAssertEqual(coach.latest?.text, "You made 6 of 30 threes from straight on.")
        // The brain has run out and throws from here on.
        await coach.ask("Who invented this wonderful old sport of ours, and in what town was it first played?")
        XCTAssertTrue(coach.latest!.text.contains("another way"))
        await coach.ask("I get nervous in games")
        XCTAssertTrue(coach.latest!.text.contains("Breathe out slowly"))
        XCTAssertFalse(coach.thinking)
    }

    @MainActor
    func testWithoutTheModelTheCoachSaysWhy() async {
        let coach = Coach(profile: player, brain: FakeBrain([]), brainProblem: { "Turn on Apple Intelligence." })
        await coach.ask("What is a pick and roll?")
        XCTAssertEqual(coach.latest?.text, "Turn on Apple Intelligence.")
        XCTAssertFalse(coach.choices.isEmpty)
        await coach.ask("My ankle hurts")
        XCTAssertTrue(coach.latest!.text.contains("rest"))
    }

    func testSetupAlwaysSaysNothingGoesToTheCloud() {
        for state in Intelligence.allCases { XCTAssertTrue(state.message.contains("to the cloud"), state.title) }
        XCTAssertTrue(Intelligence.off.title.hasSuffix("?"))
    }

    @MainActor
    func testChatsAreSavedReopenedAndContinued() async throws {
        let container = try ModelContainer(for: ChatRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext, keeper = ChatKeeper(context)
        let brain = FakeBrain(["Bend your knees.", "Three times a week."])
        let coach = Coach(profile: player, brain: brain, brainProblem: { nil })
        coach.onChange = { keeper.save($0) }
        func chats() throws -> [ChatRecord] { try context.fetch(FetchDescriptor(sortBy: [SortDescriptor(\ChatRecord.updated)])) }
        XCTAssertTrue(try chats().isEmpty)  // the opening line alone is not a chat

        await coach.ask("Why is my shot flat?")
        await coach.ask(CoachTips.workout, suggested: true)
        let first = try XCTUnwrap(try chats().first)
        XCTAssertEqual(first.title, "Why is my shot flat?")
        XCTAssertEqual(first.messages, coach.messages)  // steps too

        keeper.open(nil)
        coach.startOver()
        await coach.ask("My ankle hurts")
        XCTAssertEqual(try chats().count, 2)

        keeper.open(first)
        coach.resume(first.messages)
        await coach.ask("How often?")
        XCTAssertEqual(try chats().count, 2)
        XCTAssertEqual(first.messages.last?.text, "Three times a week.")
        let history = await brain.seen.last!.history
        XCTAssertTrue(history.contains { $0.text == "Bend your knees." })
    }

    /// Phones that already have the app hold a store with sessions and no chats.
    @MainActor
    func testAddingChatsKeepsExistingSessions() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        do {
            let old = try ModelContainer(for: SessionRecord.self, configurations: ModelConfiguration(url: url))
            let session = SessionRecord(courtType: .nba, calibration: Data(), videoFile: "a.mov")
            old.mainContext.insert(session)
            session.shots = [ShotRecord(ShotEvent(releaseTime: 1, resolvedTime: 2, result: .make, confidence: 1, feet: nil))]
            try old.mainContext.save()
        }
        let new = try ModelContainer(for: SessionRecord.self, ChatRecord.self, configurations: ModelConfiguration(url: url))
        XCTAssertEqual(try new.mainContext.fetch(FetchDescriptor<SessionRecord>()).first?.shots.count, 1)
        new.mainContext.insert(ChatRecord([CoachMessage(mine: true, text: "Hi")]))
        try new.mainContext.save()
        XCTAssertEqual(try new.mainContext.fetchCount(FetchDescriptor<ChatRecord>()), 1)
    }

    @MainActor
    func testOldTurnsAreLeftOut() {
        let long = (0..<40).map { CoachMessage(mine: $0 % 2 == 0, text: String(repeating: "word ", count: 80)) }
        let kept = Coach.recent(long)
        XCTAssertLessThanOrEqual(kept.map(\.text.count).reduce(0, +), 3000)
        XCTAssertEqual(kept.first?.mine, true)
        XCTAssertEqual(kept.last, long.last)
    }

    func testRepliesStayShort() {
        let long = String(repeating: "Take your next shot from the left side. ", count: 20)
        XCTAssertLessThanOrEqual(CoachGuard.short(long).split(separator: " ").count, CoachGuard.wordLimit)
        XCTAssertTrue(CoachGuard.short(long).hasSuffix("."))
    }

    func testInjuryAndFormGetFixedAnswers() {
        XCTAssertNotNil(CoachTips.injury("My knee hurts when I land"))
        XCTAssertNil(CoachTips.injury("Do quick shots hurt my percentage?"))
        XCTAssertNotNil(CoachTips.injury("I hurt my wrist"))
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
            XCTAssertLessThanOrEqual(turn.text.split(separator: " ").count, 45, turn.text)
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
