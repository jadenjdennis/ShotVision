import Foundation

/// The detail behind the coach's advice: each spot the player shoots from, and what it is worth.
struct PlayerProfile {
    struct Spot: Equatable {
        let zone: Zone
        let side: Pattern.Side?
        let makes, attempts: Int
        let feet: Int?  // typical distance from the rim

        var rate: Double { Double(makes) / Double(attempts) }
        var percent: Int { Int((rate * 100).rounded()) }
        /// Points a shot from here brings on average. Lets threes and twos be compared fairly.
        var points: Double { rate * (zone == .three ? 3 : 2) }
        var pointsText: String { String(format: "%.1f", points) }
        var name: String { Self.name(zone, side) }
        static func name(_ zone: Zone, _ side: Pattern.Side?) -> String {
            let shot = switch zone {
            case .layup: "layups"
            case .midrange: "midrange"
            case .three: "threes"
            case .unknown: "shots"
            }
            return switch side {
            case .left: "\(shot) from the left"
            case .right: "\(shot) from the right"
            case .center: "\(shot) from straight on"
            case nil: shot
            }
        }
        var record: String { "\(makes) of \(attempts), \(percent)%" }
    }

    struct Session {
        let court: CourtType
        let shots: [SavedShot]
    }

    /// Fewer attempts than this from a spot says too little to coach on.
    static let spotMinimum = 6

    let spots: [Spot]  // weakest first, by points per shot
    let total: Stats
    let last: Stats?
    let before: Stats?
    /// Typical distance behind the three-point line, when the player shoots from well behind it.
    let feetBehindLine: Int?
    /// Makes on the first two shots at a new spot, against the later ones there.
    let arriving: (first: Stats, later: Stats)?
    let patterns: [Pattern]
    /// Form is Beta: consistent, but not checked against true joint angles.
    let form: [FormPattern]
    let formShots: Int  // read clearly enough to use

    /// `sessions` is oldest first.
    init(sessions: [Session], settings: PipelineConfig.InsightSettings,
         formSettings: PipelineConfig.FormSettings = PipelineConfig.bundled().form) {
        let clean = sessions.map { session in
            Session(court: session.court, shots: Pattern.withoutDoubles(session.shots.sorted { $0.time < $1.time }, settings))
        }.filter { !$0.shots.isEmpty }
        let shots = clean.flatMap(\.shots)
        func stats(_ shots: [SavedShot]) -> Stats {
            Stats(shots.map { ($0.zone.rawValue, ($0.made ? ShotResult.make : .miss).rawValue) })
        }
        patterns = Pattern.find(in: clean.map(\.shots), settings: settings)
        // Misses that vary less than makes are nothing the player can use.
        form = FormPattern.find(in: clean.map(\.shots), settings: formSettings).filter { $0.kind != .vary || $0.t > 0 }
        formShots = shots.filter { shot in
            [shot.knee, shot.elbow].contains { ($0?.gap ?? .infinity) <= formSettings.max_gap_deg }
        }.count
        total = stats(shots)
        last = clean.last.map { stats($0.shots) }
        before = clean.count > 1 ? stats(clean.dropLast().flatMap(\.shots)) : nil

        let groups = Dictionary(grouping: shots.filter { $0.zone != .unknown }) { shot in
            "\(shot.zone.rawValue) \(Pattern.side(of: shot, settings: settings)?.rawValue ?? "")"
        }
        let found = groups.values.filter { $0.count >= Self.spotMinimum }.map { group in
            Spot(zone: group[0].zone, side: Pattern.side(of: group[0], settings: settings),
                 makes: group.filter(\.made).count, attempts: group.count,
                 feet: Self.middle(group.compactMap(Self.distance)).map { Int($0.rounded()) })
        }
        // Few attempts are pulled toward the player's average, so 1 of 6 does not outrank 9 of 50.
        let attempts = found.reduce(0) { $0 + $1.attempts }
        let usual = attempts == 0 ? 0 : found.reduce(0) { $0 + $1.points * Double($1.attempts) } / Double(attempts)
        func settled(_ spot: Spot) -> Double {
            (spot.points * Double(spot.attempts) + usual * 10) / Double(spot.attempts + 10)
        }
        spots = found.sorted { (settled($0), $0.name) < (settled($1), $1.name) }

        let behind = clean.flatMap { session in
            session.shots.filter { $0.zone == .three }.compactMap { shot -> Double? in
                guard let x = shot.x, let y = shot.y else { return nil }
                return CourtGeometry.distanceToThreeLine(session.court, CGPoint(x: x, y: y))
            }
        }
        feetBehindLine = behind.count >= Self.spotMinimum
            ? Self.middle(behind).map { Int($0.rounded()) }.flatMap { $0 >= 2 ? $0 : nil } : nil

        var first: [SavedShot] = [], later: [SavedShot] = []
        for session in clean {
            var place: SavedShot?, count = 0
            for shot in session.shots {
                guard let x = shot.x, let y = shot.y else { continue }
                if let old = place, hypot(x - old.x!, y - old.y!) < 5 { count += 1 } else { (place, count) = (shot, 1) }
                if count <= 2 { first.append(shot) } else { later.append(shot) }
            }
        }
        let (a, b) = (stats(first), stats(later))
        arriving = a.attempts >= 12 && b.attempts >= 12 && a.percentage! + 15 <= b.percentage! ? (a, b) : nil
    }

    private static func distance(_ shot: SavedShot) -> Double? {
        guard let x = shot.x, let y = shot.y else { return nil }
        return hypot(x, y)
    }

    private static func middle(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }

    /// Where practice pays most, and where the player is best. Nil until there are two spots to compare.
    var focus: Spot? { spots.count > 1 ? spots.first : nil }
    var best: Spot? { spots.count > 1 ? spots.last : spots.first }
    /// How often the player comes up short late in a session, when that is a clear habit.
    var fades: Pattern? { patterns.first { $0.kind == .late && $0.isWeakness } }
    var rushes: Pattern? { patterns.first { $0.kind == .quick && $0.isWeakness } }
    /// A zone with hardly any shots. Said last: it may be a choice, or missed by the camera.
    var skipped: Pattern? { patterns.first { $0.kind == .balance } }
}

extension PlayerProfile {
    init(records: [SessionRecord]) {
        self.init(sessions: records.sorted { $0.date < $1.date }.suffix(10).map {
            Session(court: CourtType(rawValue: $0.courtType) ?? .highSchool, shots: $0.savedShots)
        }, settings: PipelineConfig.bundled().insights)
    }

    /// Everything the model may use, in plain sentences.
    var facts: [String] {
        guard total.attempts > 0 else { return [] }
        var lines = ["Overall: made \(total.makes) of \(total.attempts), \(total.percentage!)%"]
        for spot in spots {
            let far = spot.feet.map { ", about \($0) ft from the rim" } ?? ""
            lines.append("\(spot.name): made \(spot.record)\(far), worth \(spot.pointsText) points per shot")
        }
        if let focus, let best {
            lines.append("Weakest spot, needs work: \(focus.name)")
            lines.append("Strongest spot: \(best.name)")
        }
        if let feetBehindLine { lines.append("Usually shoots threes from \(feetBehindLine) ft deeper than a three needs to be") }
        if let arriving {
            lines.append("First two shots at a new spot: \(arriving.first.percentage!)%. After that: \(arriving.later.percentage!)%")
        }
        if let fades { lines.append("Fades late: \(fades.detail)") }
        if let rushes { lines.append("Quick shots cost makes: \(rushes.detail)") }
        for pattern in form.prefix(2) { lines.append("Form, still in beta: \(pattern.title). \(pattern.detail)") }
        lines.append(formShots == 0 ? "Their form has not been read yet"
            : form.isEmpty ? "Form, still in beta: knee and elbow bend read on \(formShots) shots, with no clear difference between makes and misses"
            : "Only knee and elbow bend are read, nothing else about their form")
        if let last, let before, let now = last.percentage, let then = before.percentage {
            lines.append("Last session \(now)%, earlier sessions \(then)%")
        } else {
            lines.append("Only one session so far, so progress is unknown")
        }
        return lines
    }
}
