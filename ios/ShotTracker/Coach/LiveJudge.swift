import Foundation

/// Decides when something in a running session is worth saying, and what. Plain rules, so a
/// comment is instant, costs no heat and never invents a number.
struct LiveJudge {
    let settings: PipelineConfig.LiveCoachSettings
    let insights: PipelineConfig.InsightSettings

    private var lastSpoke = -Double.infinity
    private var seen = 0
    private var streakSaid = 0, coldSaid = 0
    private var spotsSaid: Set<String> = []
    private var fadeSaidAt = 0, rushSaidAt = 0, tallySaid = 0

    init(settings: PipelineConfig.LiveCoachSettings, insights: PipelineConfig.InsightSettings) {
        (self.settings, self.insights) = (settings, insights)
    }

    /// Call after each new shot, with every shot so far. Nil most of the time.
    /// `muted` keeps count without using up anything worth saying.
    mutating func comment(on all: [SavedShot], at time: Double, muted: Bool = false) -> String? {
        let shots = Pattern.withoutDoubles(all.sorted { $0.time < $1.time }, insights)
        // A shot counted twice removes itself, so nothing new was learned.
        guard shots.count > seen, let last = shots.last else {
            seen = min(seen, shots.count)
            return nil
        }
        seen = shots.count
        let run = shots.reversed().prefix { $0.made == last.made }.count
        if last.made { coldSaid = 0 } else { streakSaid = 0 }
        guard !muted, time - lastSpoke >= settings.min_gap_s else { return nil }
        guard let words = streak(last, run) ?? cold(last, run, shots) ?? fading(shots) ?? spot(last, shots)
            ?? rushing(shots) ?? tally(all) else { return nil }
        lastSpoke = time
        return words
    }

    private mutating func streak(_ last: SavedShot, _ run: Int) -> String? {
        guard last.made, run >= max(settings.streak, streakSaid + settings.streak) else { return nil }
        let first = streakSaid == 0
        streakSaid = run
        return first ? "That's \(run) in a row. Keep the same rhythm." : "\(run) in a row now. Don't change a thing."
    }

    private mutating func cold(_ last: SavedShot, _ run: Int, _ shots: [SavedShot]) -> String? {
        guard !last.made, run >= max(settings.cold, coldSaid + settings.cold) else { return nil }
        let first = coldSaid == 0
        coldSaid = run
        if !first { return "\(run) misses in a row. Take a breath, then make one from close in." }
        return last.zone == .three ? "\(run) misses in a row. Step in, make two, then move back out."
            : "\(run) misses in a row. Slow down and hold your follow-through."
    }

    /// The last ten, against everything before them.
    private mutating func fading(_ shots: [SavedShot]) -> String? {
        let recent = shots.suffix(10), before = shots.dropLast(10)
        guard before.count >= 10, shots.count - fadeSaidAt >= 20 else { return nil }
        let now = recent.filter(\.made).count, then = before.filter(\.made).count
        guard Double(now) / 10 <= Double(then) / Double(before.count) - settings.drop else { return nil }
        fadeSaidAt = shots.count
        return "\(now) of your last 10, after \(then) of \(before.count) before. Take a minute and some water."
    }

    /// One spot well below the rest. Said once a session for each spot.
    private mutating func spot(_ last: SavedShot, _ shots: [SavedShot]) -> String? {
        func name(_ shot: SavedShot) -> String { PlayerProfile.Spot.name(shot.zone, Pattern.side(of: shot, settings: insights)) }
        let here = name(last)
        guard last.zone != .unknown, !spotsSaid.contains(here) else { return nil }
        let mine = shots.filter { name($0) == here }, rest = shots.filter { $0.zone != .unknown && name($0) != here }
        guard min(mine.count, rest.count) >= settings.spot_shots else { return nil }
        func rate(_ group: [SavedShot]) -> Double { Double(group.filter(\.made).count) / Double(group.count) }
        guard rate(mine) <= rate(rest) - settings.drop else { return nil }
        spotsSaid.insert(here)
        let count = "\(mine.filter(\.made).count) of \(mine.count) on \(here)."
        return last.zone == .layup ? "\(count) Slow down and use the top corner of the square."
            : "\(count) Try five from a step closer, then come back."
    }

    private mutating func rushing(_ shots: [SavedShot]) -> String? {
        let last = Array(shots.suffix(4))
        guard last.count == 4, shots.count - rushSaidAt >= 10, last.filter(\.made).count <= 1,
              zip(last, last.dropFirst()).allSatisfy({ $1.time - $0.time < insights.quick_gap_s }) else { return nil }
        rushSaidAt = shots.count
        return "You're rushing. Set your feet before each shot."
    }

    /// Every shot, so the totals match the ones on screen.
    private mutating func tally(_ shots: [SavedShot]) -> String? {
        let level = shots.count / settings.tally
        guard level > tallySaid else { return nil }
        tallySaid = level
        return "\(shots.count) shots, \(shots.filter(\.made).count) makes. Keep going."
    }
}

extension LiveJudge {
    /// The running session in plain sentences, for questions asked during it.
    static func facts(_ all: [SavedShot], insights: PipelineConfig.InsightSettings) -> [String] {
        let shots = Pattern.withoutDoubles(all.sorted { $0.time < $1.time }, insights)
        func record(_ group: [SavedShot]) -> String {
            let makes = group.filter(\.made).count
            return "made \(makes) of \(group.count), \(Int((100 * Double(makes) / Double(group.count)).rounded()))%"
        }
        guard let last = shots.last ?? all.last else { return ["They are in a session right now, with no shots yet"] }
        var lines = ["They are in a session right now. This session so far: \(record(all))"]
        if shots.count > 10 { lines.append("Their last 10 shots: \(record(Array(shots.suffix(10))))") }
        let run = shots.reversed().prefix { $0.made == last.made }.count
        if run > 1 { lines.append("They have \(last.made ? "made" : "missed") their last \(run) shots") }
        let spots = Dictionary(grouping: shots.filter { $0.zone != .unknown }) {
            PlayerProfile.Spot.name($0.zone, Pattern.side(of: $0, settings: insights))
        }
        for (name, group) in spots.sorted(by: { $0.key < $1.key }) { lines.append("This session, \(name): \(record(group))") }
        return lines
    }
}

extension SavedShot {
    init(_ shot: ShotEvent) {
        self.init(time: shot.releaseTime, zone: shot.zone, made: shot.result == .make,
                  x: shot.courtPoint.map { Double($0.x) }, y: shot.courtPoint.map { Double($0.y) })
    }
}
