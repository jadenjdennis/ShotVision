import Foundation
import simd

/// Port of prototype/shotvision/form.py. Change Python first.
/// The absolute angles are off, by an amount that depends on where the camera is. So a shot is
/// only compared with the player's other shots from the same spot, never with a textbook.
struct FormReading: Equatable {
    let value: Double  // degrees at the deepest bend before the release
    let gap: Double  // difference between two readings of this shot, from alternate frames and crops

    init(value: Double, gap: Double) { (self.value, self.gap) = (value, gap) }

    init?(_ value: Double?, _ gap: Double?) {
        guard let value, let gap else { return nil }
        self.init(value: value, gap: gap)
    }
}

typealias Joints = [String: SIMD3<Double>]

enum FormMeasure {
    static func angle(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) -> Double? {
        let u = a - b, v = c - b, size = simd_length(u) * simd_length(v)
        return size == 0 ? nil : acos(max(-1, min(1, simd_dot(u, v) / size))) * 180 / .pi
    }

    static func read(_ frames: [(time: Double, joints: Joints)], release: Double,
                     hand: String) -> (knee: FormReading?, elbow: FormReading?) {
        let before = frames.filter { $0.time <= release + 0.05 }.map(\.joints)
        func joint(_ joints: Joints, _ side: String, _ names: [String]) -> Double? {
            let points = names.compactMap { joints["\(side)_\($0)"] }
            return points.count == 3 ? angle(points[0], points[1], points[2]) : nil
        }
        let knees = before.map { joints -> Double? in
            let both = ["left", "right"].compactMap { joint(joints, $0, ["hip", "knee", "ankle"]) }
            return both.isEmpty ? nil : mean(both)
        }
        return (reading(knees), reading(before.map { joint($0, hand, ["shoulder", "elbow", "wrist"]) }))
    }

    private static func reading(_ series: [Double?]) -> FormReading? {
        func half(_ start: Int) -> [Double?] { stride(from: start, to: series.count, by: 2).map { series[$0] } }
        guard let whole = deepest(series), let even = deepest(half(0)), let odd = deepest(half(1)) else { return nil }
        return FormReading(value: whole, gap: abs(even - odd))
    }

    /// Smallest value after a 5-frame median, so one bad frame cannot set it.
    private static func deepest(_ series: [Double?]) -> Double? {
        let known = series.compactMap { $0 }
        guard known.count >= 5 else { return nil }
        return known.indices.map { median(Array(known[max(0, $0 - 2)..<min(known.count, $0 + 3)])) }.min()
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }
}

struct FormPattern: Equatable {
    enum Kind: String {
        case spot  // how much one spot varies
        case vary  // how much misses vary, against makes
        case shift  // how far misses bend, against makes
    }
    enum Metric: String, CaseIterable { case knee, elbow }

    let kind: Kind
    let metric: Metric
    let spot: SavedShot?  // the first shot from there
    /// Degrees from the player's own middle, for the spot or for the misses, against the rest.
    let mine, others: Double
    let shots: Int
    /// Noise units; above 0 means more varied, or for `shift` less bend.
    let t: Double
}

extension FormPattern {
    private typealias Stray = (away: Double, made: Bool)
    private typealias Spot = (first: SavedShot, strays: [Stray], gaps: [Double])

    static func find(in sessions: [[SavedShot]], settings: PipelineConfig.FormSettings) -> [FormPattern] {
        var found: [FormPattern] = []
        for metric in Metric.allCases {
            let spots = strays(sessions, metric, settings)
            guard !spots.isEmpty else { continue }

            func compare(_ kind: Kind, _ spot: SavedShot?, _ mine: [Double], _ rest: [Double],
                         _ gaps: [Double]) {
                guard min(mine.count, rest.count) >= settings.min_shots else { return }
                let t = score(mine, rest), a = FormMeasure.mean(mine), b = FormMeasure.mean(rest)
                let size = kind == .shift ? abs(a - b) : max(a, b) / 2
                // The camera reads some spots worse than others, so the noise is that spot's own.
                guard abs(t) >= settings.min_t, size >= FormMeasure.mean(gaps) else { return }
                found.append(FormPattern(kind: kind, metric: metric, spot: spot, mine: a, others: b,
                                         shots: mine.count, t: t))
            }
            for i in spots.indices {
                let rest = spots.indices.filter { $0 != i }.flatMap { spots[$0].strays.map { abs($0.away) } }
                compare(.spot, spots[i].first, spots[i].strays.map { abs($0.away) }, rest, spots[i].gaps)
            }
            let every = spots.flatMap(\.strays), gaps = spots.flatMap(\.gaps)
            let misses = every.filter { !$0.made }.map(\.away), makes = every.filter(\.made).map(\.away)
            compare(.vary, nil, misses.map(abs), makes.map(abs), gaps)
            compare(.shift, nil, misses, makes, gaps)
        }
        return found.sorted { abs($0.t) > abs($1.t) }
    }

    /// The middle is taken within one session, because the camera stands somewhere else in the next.
    private static func strays(_ sessions: [[SavedShot]], _ metric: Metric, _ settings: PipelineConfig.FormSettings) -> [Spot] {
        func near(_ a: SavedShot, _ b: SavedShot) -> Bool {
            hypot(a.x! - b.x!, a.y! - b.y!) < settings.spot_ft
        }
        var spots: [Spot] = []
        for session in sessions {
            var groups: [[(shot: SavedShot, reading: FormReading)]] = []
            for shot in session where shot.x != nil && shot.y != nil {
                guard let reading = metric == .knee ? shot.knee : shot.elbow,
                      reading.gap <= settings.max_gap_deg else { continue }
                if let home = groups.firstIndex(where: { near($0[0].shot, shot) }) {
                    groups[home].append((shot, reading))
                } else {
                    groups.append([(shot, reading)])
                }
            }
            for group in groups where group.count >= settings.min_shots {
                let middle = FormMeasure.median(group.map(\.reading.value))
                let gaps = group.map(\.reading.gap)
                let away: [Stray] = group.map { ($0.reading.value - middle, $0.shot.made) }
                if let home = spots.firstIndex(where: { near($0.first, group[0].shot) }) {
                    spots[home].strays += away
                    spots[home].gaps += gaps
                } else {
                    spots.append((group[0].shot, away, gaps))
                }
            }
        }
        return spots
    }

    /// Pooled t: a small group that happens to agree must not look certain.
    private static func score(_ a: [Double], _ b: [Double]) -> Double {
        func squares(_ v: [Double]) -> Double {
            let middle = FormMeasure.mean(v)
            return v.reduce(0) { $0 + ($1 - middle) * ($1 - middle) }
        }
        let pooled = (squares(a) + squares(b)) / Double(a.count + b.count - 2)
        guard pooled > 0 else { return 0 }
        return (FormMeasure.mean(a) - FormMeasure.mean(b))
            / (pooled * (1 / Double(a.count) + 1 / Double(b.count))).squareRoot()
    }
}

// MARK: - Words

extension FormPattern {
    /// Something to fix, rather than something that already works.
    var isWeakness: Bool { kind == .shift || t > 0 }

    private var joint: String { metric == .knee ? "knee bend" : "elbow bend" }
    var place: String? {
        spot.map { PlayerProfile.Spot.name($0.zone, Pattern.side(of: $0, settings: PipelineConfig.bundled().insights)) }
    }
    private func degrees(_ value: Double) -> Int { Int(abs(value).rounded()) }

    var title: String {
        switch kind {
        case .spot: "\(t > 0 ? "Uneven" : "Steady") \(joint): \(place ?? "")"
        case .vary: "Your \(joint) varies more on \(t > 0 ? "misses" : "makes")"
        case .shift: "You bend your \(metric == .knee ? "knees" : "elbow") \(t > 0 ? "less" : "more") on misses"
        }
    }

    var detail: String {
        switch kind {
        case .spot: "It varies by about \(degrees(mine))° there, against \(degrees(others))° at your other spots."
        case .vary: "It varies by about \(degrees(mine))° on misses, against \(degrees(others))° on makes."
        case .shift: "About \(degrees(mine - others))° \(t > 0 ? "less" : "more") than on makes from the same spots."
        }
    }

    /// One thing to do about it.
    var cue: String {
        switch (kind, metric) {
        case (.shift, .knee): t > 0 ? "Sit a little deeper before you go up." : "Don't sink so deep before you go up."
        case (.shift, .elbow): t > 0 ? "Bring the ball back a little further before you release." : "Don't pull the ball back so far."
        case (_, .knee): "Before each shot, dip to the same depth."
        case (_, .elbow): "Bring the ball to the same set point before each shot."
        }
    }

    var symbol: String { metric == .knee ? "figure.strengthtraining.functional" : "figure.basketball" }
}
