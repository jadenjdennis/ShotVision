import Foundation

struct CoachStep: Equatable, Codable {
    let title, detail: String
}

struct CoachTurn: Equatable {
    var text: String
    var steps: [CoachStep] = []
    var choices: [String]
}

/// Answers the app works out itself, from the player's own numbers. Used for the suggestions
/// the player taps; their own words go to the model.
enum CoachTips {
    static let workout = "Build me a workout", why = "Why that spot?", good = "What am I good at?"
    static let progress = "Am I improving?", more = "What else?", myForm = "How's my form?"

    static func opening(_ p: PlayerProfile) -> CoachTurn {
        if p.total.attempts == 0 {
            return CoachTurn(text: "Record a session first, then I can tell you what your shots show.", choices: [])
        }
        guard let focus = p.focus else {
            return CoachTurn(text: "You've made \(p.total.makes) of \(p.total.attempts). Shoot at least \(PlayerProfile.spotMinimum) from two or more spots and I can compare them.",
                             choices: [progress])
        }
        let where_ = focus.feet.map { ", from about \($0) ft" } ?? ""
        var text = "Your best chance to improve is \(focus.name): \(focus.record)\(where_)."
        if focus.zone == .three, let behind = p.feetBehindLine {
            text += " That's \(behind) ft deeper than a three needs to be, so start by moving in."
        } else if let arriving = p.arriving {
            text += " You also start cold at new spots: \(arriving.first.percentage!)% on your first two shots, \(arriving.later.percentage!)% after."
        }
        return CoachTurn(text: text, choices: [workout, why] + (p.formShots > 0 ? [myForm] : []) + [good])
    }

    /// Nil when the question is not one of these.
    static func answer(_ question: String, _ p: PlayerProfile) -> CoachTurn? {
        let asked = question.lowercased()
        func has(_ words: String...) -> Bool { words.contains { asked.contains($0) } }
        guard p.total.attempts > 0 else { return opening(p) }
        if has("workout", "drill", "practice plan", "training plan", "next session", "how many shots should", "how many should") { return plan(p) }
        if has("why that spot", "why there", "threes or", "or threes", "midrange or", "or midrange") { return reason(p) }
        if has("good at", "best spot", "strength", "strongest") { return strengths(p) }
        if has("improving", "getting better", "progress") { return trend(p) }
        if has("what else", "anything else") { return others(p) }
        if has("work on", "weakest", "weakness", "should i focus") { return opening(p) }
        return nil
    }

    // MARK: - Workout

    /// One more make than the player's usual from there: a stretch, but one they can reach.
    static func goal(_ spot: PlayerProfile.Spot, of count: Int) -> Int {
        min(count, Int((spot.rate * Double(count)).rounded()) + 1)
    }

    private static func usual(_ spot: PlayerProfile.Spot, of count: Int) -> String {
        let makes = Int((spot.rate * Double(count)).rounded())
        return makes == 0 ? "you usually make fewer than 1" : "you usually make \(makes)"
    }

    private static func plan(_ p: PlayerProfile) -> CoachTurn {
        guard let focus = p.focus, let best = p.best else { return opening(p) }
        let sets = 4, each = 6
        // A form cue only where it was seen: at this spot, or on misses everywhere.
        let cue = p.form.first { $0.isWeakness && ($0.place == nil || $0.place == focus.name) }?.cue
        let move = focus.zone == .three ? p.feetBehindLine : nil
        var steps = [
            CoachStep(title: "Warm up: \(best.name)", detail: "10 shots from your best spot (\(best.percent)%)."),
            CoachStep(title: "Main: \(focus.name)",
                      detail: "\(sets) sets of \(each), a minute between. "
                        + (move.map { "Move in about \($0) ft from where you usually shoot. " } ?? "")
                        + (cue.map { "\($0) " } ?? "")
                        + "Goal: \(goal(focus, of: each)) of \(each); \(usual(focus, of: each))."),
        ]
        if p.fades != nil {
            steps.append(CoachStep(title: "Finish tired: \(best.name)",
                                   detail: "Jog the court twice, then 10 shots. Goal: \(goal(best, of: 10)). Late shots are where you drop off."))
        } else if p.arriving != nil {
            steps.append(CoachStep(title: "Switch spots",
                                   detail: "12 shots, a new spot every 2. You start cold at new spots, so this trains the first one."))
        } else if p.rushes != nil {
            steps.append(CoachStep(title: "Slow it down",
                                   detail: "10 from the same spot, with a full reset before each. Quick shots cost you makes."))
        } else {
            steps.append(CoachStep(title: "Test: \(focus.name)",
                                   detail: "10 in a row. Goal: \(goal(focus, of: 10)); \(usual(focus, of: 10))."))
        }
        return CoachTurn(text: "This goes after \(focus.name), your weakest spot so far. Record it and I'll compare.",
                         steps: steps, choices: [why, good, more])
    }

    // MARK: - Reasons

    private static func reason(_ p: PlayerProfile) -> CoachTurn {
        guard let focus = p.focus, let best = p.best else { return opening(p) }
        let few = focus.attempts < 20 ? " It's only \(focus.attempts) shots, so check it again next session." : ""
        return CoachTurn(text: "A shot there brings you \(focus.pointsText) points on average. \(sentence(best.name)) bring \(best.pointsText). That's your widest gap.\(few)",
                         choices: [workout, good, progress])
    }

    private static func strengths(_ p: PlayerProfile) -> CoachTurn {
        guard let best = p.best else { return opening(p) }
        let far = best.feet.map { ", about \($0) ft out" } ?? ""
        return CoachTurn(text: "\(sentence(best.name)): \(best.record)\(far). That's \(best.pointsText) points a shot, your best. Use it to warm up and to steady yourself after misses.",
                         choices: [workout, progress, more])
    }

    private static func trend(_ p: PlayerProfile) -> CoachTurn {
        guard let last = p.last, let before = p.before, let now = last.percentage, let then = before.percentage else {
            return CoachTurn(text: "I need a second session to compare. So far you've made \(p.total.makes) of \(p.total.attempts).",
                             choices: [workout, good])
        }
        let change = p.patterns.first { $0.kind == .change }
        let verdict = switch change?.isWeakness {
        case true: "That's a real dip, even allowing for where you shot from."
        case false: "That's a real step up, even allowing for where you shot from."
        default: "That's within normal luck, so I wouldn't read into it yet."
        }
        return CoachTurn(text: "Last session you hit \(now)%, against \(then)% before. \(verdict)", choices: [workout, good, more])
    }

    /// The next most useful things, one at a time would hide them, so two at most.
    private static func others(_ p: PlayerProfile) -> CoachTurn {
        var notes: [String] = []
        if let fades = p.fades { notes.append("You fade late: \(fades.makes) of \(fades.attempts) in the last third of your sessions, where I'd expect about \(Int(fades.expected.rounded())).") }
        if let arriving = p.arriving { notes.append("You start cold at new spots: \(arriving.first.percentage!)% on your first two shots, \(arriving.later.percentage!)% after.") }
        if let rushes = p.rushes { notes.append("Quick shots cost you: \(rushes.makes) of \(rushes.attempts), where I'd expect about \(Int(rushes.expected.rounded())).") }
        if p.spots.count > 2 { notes.append("Next weakest is \(p.spots[1].name): \(p.spots[1].record).") }
        if let zone = p.skipped?.zone { notes.append("I counted almost no \(zone == .layup ? "layups" : zone == .three ? "threes" : "midrange shots"). If you took some, the camera missed them.") }
        return CoachTurn(text: notes.isEmpty ? "That's everything your shots show for now." : notes.prefix(2).joined(separator: " "),
                         choices: [workout, good, progress])
    }

    static func suggestion(_ question: String, _ p: PlayerProfile) -> CoachTurn? {
        question == myForm ? form(question, p) : answer(question, p)
    }

    static func isAboutPractice(_ question: String) -> Bool {
        question.lowercased().contains(/\b(shooting (?:workout|practice|plan|drills?)|(?:what|where) should i (?:work|practice|practise|focus|shoot)|next session|my workout|weakest|build me|workout for me)\b/)
    }

    static func workoutLines(_ p: PlayerProfile) -> [String] {
        p.total.attempts > 0 ? plan(p).steps.map { "\($0.title). \($0.detail)" } : []
    }

    private static func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    // MARK: - Injuries and form

    static func injury(_ question: String) -> CoachTurn? {
        // "Does it hurt my shot?" is not about an injury.
        let asked = question.lowercased().replacing(
            /\bhurt(s|ing)?\s+(my|your|the|our)\s+(\w+\s+)?(shot|shots|shooting|percentage|accuracy|game|form|chances|team|score|stats)\b/, with: "")
        guard asked.contains(/\b(hurt|hurts|hurting|pain|painful|injur\w*|sprain\w*|dizzy|swollen|sore)\b/)
        else { return nil }
        return CoachTurn(text: "Stop shooting for now and rest. If it doesn't ease or it's bad, see a doctor or trainer before you play again.",
                         choices: [])
    }

    /// What was measured, for the "How's my form?" suggestion.
    static func form(_ question: String, _ p: PlayerProfile) -> CoachTurn? {
        let asked = question.lowercased()
        guard asked.contains(/\b(form|elbow|wrist|knees?|arms?|hands?|feet|footwork|release|stance|follow.through)\b/)
        else { return nil }
        let next = [workout, good]
        if !asked.contains(/\b(form|elbow|knees?|arms?)\b/) {
            return CoachTurn(text: "I only read knee and elbow bend so far. For the rest, a pro's video is the best way to compare.",
                             choices: [myForm] + next)
        }
        guard p.formShots > 0 else {
            return CoachTurn(text: "I haven't read your form yet. I do that from the video after a session, while the app is open.",
                             choices: next)
        }
        // The part they asked about first, then whatever stands out most.
        let metric: FormPattern.Metric? = asked.contains(/\bknees?\b/) ? .knee : asked.contains(/\b(elbow|arms?)\b/) ? .elbow : nil
        guard let found = p.form.first(where: { metric == nil || $0.metric == metric }) else {
            let what = switch metric { case .knee: "knee bend"; case .elbow: "elbow bend"; case nil: "knee and elbow bend" }
            return CoachTurn(text: "I compared your \(what) on \(p.formShots) shots, and nothing clearly separates your makes from your misses. More shots from the same spots will sharpen this. Form is still in beta.",
                             choices: next)
        }
        let cue = found.isWeakness ? " \(found.cue)" : ""
        return CoachTurn(text: "\(found.title). \(found.detail)\(cue) Form is still in beta.", choices: next)
    }
}
