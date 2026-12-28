import Foundation
import FoundationModels
import Observation
import os

/// Everything the coach knows, worked out by the app. The model only words it.
struct CoachFacts {
    let patterns: [Pattern]
    let lines: [String]

    init(sessions: [SessionRecord]) {
        patterns = Pattern.find(in: sessions)
        let recent = sessions.filter { !$0.shots.isEmpty }.sorted { $0.date < $1.date }.suffix(10)
        let shots = recent.flatMap(\.shots).map { (zone: $0.zone, result: $0.result) }
        var lines: [String] = []
        for zone in [Zone.layup, .midrange, .three] {
            let stats = Stats(shots, zone: zone)
            if let percentage = stats.percentage {
                lines.append("\(zone.title): made \(stats.makes) of \(stats.attempts), \(percentage)%")
            }
        }
        // Stated outright, or the model makes up progress.
        if !lines.isEmpty && !patterns.contains(where: { $0.kind == .change }) {
            lines.append("Progress: no clear change between sessions yet")
        }
        self.lines = lines + patterns.prefix(4).map(Self.line)
    }

    /// Says outright which is which: the model mixes up strengths and weaknesses otherwise.
    static func line(_ pattern: Pattern) -> String {
        "\(pattern.isWeakness ? "Needs work" : "Strength"): \(pattern.title). \(pattern.detail)"
    }

    init(patterns: [Pattern], lines: [String]) { (self.patterns, self.lines) = (patterns, lines) }

    /// What to work on first.
    var focus: Pattern? { patterns.first(where: \.isWeakness) }
    var topic: VideoTopic { focus?.topic ?? .form }
}

struct CoachTurn: Equatable {
    let text: String
    let choices: [String]
}

/// Fixed wording from the same facts, for when the on-device model cannot be used.
enum CoachTips {
    static let drill = "Give me a drill", more = "What else?", good = "What am I good at?"

    static func opening(_ facts: CoachFacts) -> CoachTurn {
        if facts.lines.isEmpty {
            return CoachTurn(text: "Record a session first, then I can tell you what your shots show.", choices: [])
        }
        guard let focus = facts.focus else {
            return CoachTurn(text: "No clear weak spot yet. Keep recording and I'll look for patterns.",
                             choices: [good, drill])
        }
        return CoachTurn(text: "\(focus.title). \(focus.detail)", choices: [drill, good, more])
    }

    static func answer(_ question: String, _ facts: CoachFacts) -> CoachTurn {
        let asked = question.lowercased()
        if asked.contains("drill") || asked.contains("practice") || asked.contains("fix") {
            return CoachTurn(text: drillText(facts.focus), choices: [good, more])
        }
        if asked.contains("work on") || asked.contains("focus") || asked.contains("improve") { return opening(facts) }
        if asked.contains("good") || asked.contains("best") {
            let strength = facts.patterns.first { !$0.isWeakness }
            return CoachTurn(text: strength.map { "\($0.title). \($0.detail)" }
                             ?? "Nothing stands out from your usual yet. More shots will show it.",
                             choices: [drill, more])
        }
        if asked.contains("else") || asked.contains("more"), let next = facts.patterns.filter(\.isWeakness).dropFirst().first {
            return CoachTurn(text: "\(next.title). \(next.detail)", choices: [drill, good])
        }
        if asked.contains("else") || asked.contains("more") {
            return CoachTurn(text: "That's everything your shots show for now.", choices: [drill, good])
        }
        return CoachTurn(text: "I can't answer that one from your shots. Here's what I can help with.",
                         choices: [drill, good, more])
    }

    /// Never left to the model.
    static func injury(_ question: String) -> CoachTurn? {
        guard question.lowercased().contains(/\b(hurt|hurts|hurting|pain|painful|injur\w*|sprain\w*|dizzy|swollen|sore)\b/)
        else { return nil }
        return CoachTurn(text: "Stop shooting for now and rest. If it doesn't ease or it's bad, see a doctor or trainer before you play again.",
                         choices: [])
    }

    /// Form is not measured yet, and the model's own technique advice is not reliable.
    static func form(_ question: String) -> CoachTurn? {
        guard question.lowercased().contains(/\b(form|elbow|wrist|knees?|arms?|hands?|feet|footwork|release|stance|follow.through)\b/)
        else { return nil }
        return CoachTurn(text: "I can't see your form yet, only where you shoot from and what goes in. A pro's video is the best way to compare.",
                         choices: [drill, good])
    }

    /// Nil when the question is not one the fixed tips cover.
    static func known(_ question: String, _ facts: CoachFacts) -> String? {
        let turn = answer(question, facts)
        return turn.text.hasPrefix("I can't answer") ? nil : turn.text
    }

    private static func drillText(_ focus: Pattern?) -> String {
        switch focus?.kind {
        case .spot: "Go to that spot and take 10 shots. Rest, then repeat until you make 5 of 10 twice."
        case .late: "End your next session with 10 shots from your easiest spot. Rest between shots and stay on your legs."
        case .quick: "Take 10 shots and set your feet fully before each one. Don't rush the next ball."
        case .change: "Start next time with 10 close shots, then step back only after 3 makes in a row."
        case .balance: "Add 10 shots from that zone at the start of your next session."
        case nil: "Take 10 shots from each of 5 spots and keep count. That gives me more to compare."
        }
    }
}

/// Checks on the model's words before the player sees them.
enum CoachGuard {
    static let wordLimit = 40

    /// Any percentage or "x of y" must come from the facts. The app's numbers are the only ones.
    static func numbersAreReal(_ text: String, facts: CoachFacts) -> Bool {
        let known = facts.lines.joined(separator: " ")
        func claims(_ text: String) -> Set<String> {
            var found = Set(text.matches(of: /(\d+)\s*(?:%|percent)/).map { "\($0.1)%" })
            for match in text.matches(of: /(\d+)\s*(?:of|out of|for|\/)\s*(\d+)/) { found.insert("\(match.1)/\(match.2)") }
            return found
        }
        return claims(text).isSubset(of: claims(known))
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
    @Guide(description: "One or two short spoken sentences, at most 35 words, with one suggestion.")
    let reply: String
    @Guide(description: """
        Follow-up questions the player could ask the coach next, each 2 to 5 words, \
        such as "Why does that help?", "Make it harder" or "What about my threes?"
        """, .count(2...3))
    let choices: [String]
}

@MainActor @Observable
final class Coach {
    private(set) var turn: CoachTurn
    private(set) var thinking = false
    /// False when fixed tips are standing in for the model.
    private(set) var usesModel: Bool
    let facts: CoachFacts

    @ObservationIgnored private var session: LanguageModelSession?
    private static let log = Logger(subsystem: "ShotTracker", category: "coach")

    init(facts: CoachFacts, model: SystemLanguageModel = .default) {
        self.facts = facts
        turn = CoachTips.opening(facts)
        usesModel = model.isAvailable && !facts.lines.isEmpty
        if usesModel { session = makeSession() }
    }

    private func makeSession() -> LanguageModelSession {
        LanguageModelSession(instructions: """
            You are a friendly basketball shooting coach in an app. The player shoots alone.
            These facts, counted by the app, are all you know about them:
            \(facts.lines.map { "- \($0)" }.joined(separator: "\n"))
            Give one practical suggestion at a time, in plain words.
            Suggest practising what needs work, not what is already a strength.
            Only use numbers from the facts. If the facts do not answer something, say so.
            Suggest where to shoot from, how many shots and when to rest. Do not give advice about body \
            position or technique; you have never seen the player shoot.
            Only talk about basketball practice.
            """)
    }

    func ask(_ question: String) async {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !thinking else { return }
        thinking = true
        defer { thinking = false }
        if let fixed = CoachTips.injury(question) ?? CoachTips.form(question) {
            turn = fixed
            return
        }
        turn = await modelAnswer(question) ?? CoachTips.answer(question, facts)
    }

    private func modelAnswer(_ question: String) async -> CoachTurn? {
        guard let session else { return nil }
        do {
            // The app's own answer, when it has one, keeps a small model on track.
            let hint = CoachTips.known(question, facts).map { "\nBase your reply on this: \($0)" } ?? ""
            let prompt = question + hint
            let answer = try await session.respond(to: prompt, generating: CoachAnswer.self).content
            guard CoachGuard.numbersAreReal(answer.reply, facts: facts), !answer.reply.isEmpty else {
                Self.log.notice("Reply had numbers that are not the player's")
                return nil
            }
            return CoachTurn(text: CoachGuard.short(answer.reply),
                             choices: answer.choices.filter { !$0.isEmpty }.prefix(3).map { String($0.prefix(40)) })
        } catch {
            Self.log.notice("Model gave no reply: \(String(describing: error), privacy: .public)")
            // A refusal or a conversation too long for the model: start a clean one.
            self.session = makeSession()
            return nil
        }
    }
}
