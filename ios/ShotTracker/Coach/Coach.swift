import Foundation
import Observation
import os

struct CoachMessage: Identifiable, Equatable, Codable, Sendable {
    var id = UUID()
    let mine: Bool  // said by the player
    let text: String
    var steps: [CoachStep] = []
}

/// One conversation. The app answers its own suggestions from the player's numbers; anything
/// typed or spoken goes to the on-device model.
@MainActor @Observable
final class Coach {
    private(set) var messages: [CoachMessage] = []
    private(set) var choices: [String] = []
    private(set) var thinking = false
    let profile: PlayerProfile
    /// Called with the whole conversation whenever something is said.
    @ObservationIgnored var onChange: (([CoachMessage]) -> Void)?

    @ObservationIgnored private let brain: any CoachBrain
    @ObservationIgnored private let brainProblem: () -> String?
    /// What is happening right now, during a session. Read again for every question.
    @ObservationIgnored private let now: () -> [String]
    @ObservationIgnored private let wordLimit: Int
    @ObservationIgnored private var conversation = UUID()
    private static let log = Logger(subsystem: "ShotTracker", category: "coach")

    init(profile: PlayerProfile, brain: any CoachBrain = OnDeviceBrain(),
         brainProblem: @escaping () -> String? = { OnDeviceBrain.problem },
         wordLimit: Int = CoachGuard.wordLimit, now: @escaping () -> [String] = { [] }) {
        (self.profile, self.brain, self.brainProblem, self.now) = (profile, brain, brainProblem, now)
        self.wordLimit = wordLimit
        startOver()
    }

    var latest: CoachMessage? { messages.last { !$0.mine } }

    func startOver() {
        let opening = CoachTips.opening(profile)
        resume([CoachMessage(mine: false, text: opening.text, steps: opening.steps)])
        choices = opening.choices
    }

    func resume(_ old: [CoachMessage]) {
        // A reply still being written belongs to the conversation that was left.
        (conversation, thinking) = (UUID(), false)
        messages = old
        choices = profile.total.attempts > 0 ? [CoachTips.workout, CoachTips.good, CoachTips.progress] : []
    }

    /// `suggested` for a tapped suggestion, which the app answers itself.
    func ask(_ question: String, suggested: Bool = false) async {
        let question = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !question.isEmpty, !thinking else { return }
        let history = Self.recent(messages)
        messages.append(CoachMessage(mine: true, text: question))
        onChange?(messages)
        if let fixed = CoachTips.injury(question) ?? (suggested ? CoachTips.suggestion(question, profile) : nil) {
            add(fixed)
            return
        }
        if let problem = brainProblem() {
            add(CoachTurn(text: problem, choices: choices))
            return
        }
        let mine = conversation
        thinking = true
        let reply = await answer(question, history)
        guard mine == conversation else { return }
        thinking = false
        add(CoachTurn(text: reply ?? "I couldn't find a good answer to that. Try asking it another way.", choices: choices))
    }

    private func add(_ turn: CoachTurn) {
        messages.append(CoachMessage(mine: false, text: turn.text, steps: turn.steps))
        choices = turn.choices
        onChange?(messages)
    }

    private func answer(_ question: String, _ history: [CoachMessage]) async -> String? {
        let facts = profile.facts + now()
        let personal = Self.isPersonal(question), practice = CoachTips.isAboutPractice(question)
        // "What drill helps with that?" only makes sense with the question before it.
        let before = !personal && Self.isFollowUp(question) ? history.last(where: \.mine)?.text ?? "" : ""
        let notes = CoachNotes.matching(question + " " + before)
        let instructions = Self.instructions(personal ? facts : nil,
                                             workout: practice ? CoachTips.workoutLines(profile) : [],
                                             notes: notes, words: wordLimit - 10)
        // Numbers the player brought up are theirs to have repeated.
        let known = (facts + CoachTips.workoutLines(profile) + history.filter(\.mine).map(\.text) + [question]).joined(separator: "\n")
        var partial: String?
        // Second try without the earlier turns, which may be what the model tripped on.
        for past in [history, []] {
            do {
                let raw = CoachGuard.plain(try await brain.reply(to: question, instructions: instructions, history: past))
                let safe = CoachGuard.withoutInventedStats(raw, known: known)
                if safe.count == raw.count, !raw.isEmpty { return CoachGuard.short(raw, limit: wordLimit) }
                Self.log.notice("Reply had shooting figures the app never counted")
                if partial == nil, !safe.isEmpty { partial = CoachGuard.short(safe, limit: wordLimit) }
            } catch {
                Self.log.notice("Model gave no reply: \(String(describing: error), privacy: .public)")
            }
        }
        // The model gave nothing usable, or its safety check refused. What the app knows is better than nothing.
        return partial ?? (personal || practice ? CoachTips.answer(question, profile)?.text : nil) ?? notes.first.map { CoachGuard.short(CoachNotes.spoken($0), limit: wordLimit) }
    }

    nonisolated static func isFollowUp(_ question: String) -> Bool {
        question.split(separator: " ").count <= 4
            || question.count < 60 && question.lowercased().contains(/\b(that|it|this|those|these|them|another|else|instead)\b/)
    }

    /// The end of the conversation, small enough to leave the model room to answer.
    nonisolated static func recent(_ messages: [CoachMessage]) -> [CoachMessage] {
        var kept: [CoachMessage] = [], size = 0
        for message in messages.reversed().prefix(10) {
            size += message.text.count
            if size > 3000 { break }
            kept.insert(message, at: 0)
        }
        // The model expects the player to speak first.
        return Array(kept.drop { !$0.mine })
    }

    /// Whether the player's own numbers belong in the answer. With them always in view, the
    /// model works them into everything.
    nonisolated static func isPersonal(_ question: String) -> Bool {
        question.lowercased().contains(/\b(am i|do i|did i|have i|was i|should i (?:shoot|work|practice|practise|focus|take)|my (?:\w+ )?(?:shot|shots|shooting|percentages?|stats?|numbers|threes|3s|midrange|layups|spots?|sessions?|weakness\w*|strengths?|progress|form|elbow|knees?|streak)|i(?:'m| am) (?:shooting|making|missing|hitting)|for me|doing|change|so far|today|this session|last (?:\w+ )?shots?)\b/)
    }

    /// `facts` is nil when the question is not about the player's own shooting.
    nonisolated static func instructions(_ facts: [String]?, workout: [String] = [], notes: [String] = [], words: Int = 80) -> String {
        var parts = ["""
            You are a warm, direct, experienced basketball coach talking with a player. Answer their exact question in the \
            first sentence, then add the one or two details that help most. Use plain spoken sentences, at most \(words) words, \
            with no lists or headings. Do not introduce yourself, and do not repeat what you already said.
            Anything a player might ask is welcome: technique, drills, rules, tactics, fitness, food, nerves, pros and history. \
            Only if a question has nothing to do with sport, such as homework, say in one friendly sentence that you stick to basketball.
            You cannot see the player, so never say you saw their form. If you are not sure of a fact, say so.
            """]
        if !notes.isEmpty { parts.append("Coaching notes that are correct. Use what fits the question:\n" + notes.joined(separator: "\n")) }
        if let facts {
            parts.append("What the app has counted for this player:\n"
                + (facts.isEmpty ? "No sessions recorded yet." : facts.joined(separator: "\n"))
                + "\nWhen you mention their shooting, copy these numbers exactly, with the spot they belong to. If the answer is not here, say the app has not counted it.")
        }
        if !workout.isEmpty { parts.append("The workout to suggest:\n" + workout.joined(separator: "\n")) }
        return parts.joined(separator: "\n\n")
    }
}
