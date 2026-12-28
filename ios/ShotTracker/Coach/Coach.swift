import Foundation
import FoundationModels
import Observation
import os

/// Checks on the model's words before the player sees them.
enum CoachGuard {
    static let wordLimit = 45

    /// Every number must come from the facts or the question. The model invents them otherwise.
    static func numbersAreReal(_ text: String, allowed: String) -> Bool {
        func numbers(_ text: String) -> Set<String> { Set(text.matches(of: /\d+(?:\.\d+)?/).map { String($0.0) }) }
        return numbers(text).isSubset(of: numbers(allowed))
    }

    /// Whole sentences up to the limit, so a long answer never fills the screen.
    static func short(_ text: String) -> String {
        var kept = "", words = 0
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, stop in
            guard let sentence else { return }
            words += sentence.split(whereSeparator: \.isWhitespace).count
            if words > wordLimit && !kept.isEmpty { stop = true } else { kept += sentence }
        }
        let all = kept.split(whereSeparator: \.isWhitespace)
        let result = all.count > wordLimit ? all.prefix(wordLimit).joined(separator: " ") + "…" : kept
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@Generable
struct CoachAnswer {
    @Guide(description: "A direct answer in one or two short sentences, at most 40 words. Names the spot and its numbers.")
    let reply: String
}

/// The app answers what it can work out. The on-device model takes the open questions.
@MainActor @Observable
final class Coach {
    private(set) var turn: CoachTurn
    private(set) var thinking = false
    /// False when there is no model for open questions.
    let usesModel: Bool
    let profile: PlayerProfile

    @ObservationIgnored private var session: LanguageModelSession?
    @ObservationIgnored private let known: String
    private static let log = Logger(subsystem: "ShotTracker", category: "coach")

    init(profile: PlayerProfile, model: SystemLanguageModel = .default) {
        self.profile = profile
        turn = CoachTips.opening(profile)
        let workout = CoachTips.answer(CoachTips.workout, profile)?.steps.map { "\($0.title). \($0.detail)" } ?? []
        known = (profile.facts + (workout.isEmpty ? [] : ["The workout to suggest:"] + workout)).joined(separator: "\n")
        usesModel = model.isAvailable && profile.total.attempts > 0
        if usesModel { session = makeSession() }
    }

    private func makeSession() -> LanguageModelSession {
        LanguageModelSession(instructions: """
            You are a basketball shooting coach in an app. The player shoots alone.
            This is all you know about them, counted by the app:
            \(known)
            Answer the exact question first, using their own spots and numbers from above.
            Never write a number that is not above. If the facts do not answer something, say so plainly.
            When you suggest practice, use the workout above. Do not make up another one.
            Do not give advice about body position or technique; you have never seen the player shoot.
            Only talk about basketball practice.
            """)
    }

    func ask(_ question: String) async {
        let question = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !question.isEmpty, !thinking else { return }
        if let fixed = CoachTips.injury(question) ?? CoachTips.form(question) ?? CoachTips.answer(question, profile) {
            turn = fixed
            return
        }
        thinking = true
        defer { thinking = false }
        turn = await modelAnswer(question) ?? CoachTips.unknown(profile)
    }

    private func modelAnswer(_ question: String) async -> CoachTurn? {
        guard let session else { return nil }
        do {
            let reply = try await session.respond(to: question, generating: CoachAnswer.self).content.reply
            guard !reply.isEmpty, CoachGuard.numbersAreReal(reply, allowed: known + question) else {
                Self.log.notice("Reply had numbers that are not the player's")
                return nil
            }
            return CoachTurn(text: CoachGuard.short(reply), choices: [CoachTips.workout, CoachTips.good, CoachTips.progress])
        } catch {
            Self.log.notice("Model gave no reply: \(String(describing: error), privacy: .public)")
            // A refusal or a conversation too long for the model: start a clean one.
            self.session = makeSession()
            return nil
        }
    }
}
