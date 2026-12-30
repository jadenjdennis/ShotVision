import Foundation

/// One saved shot, with only what the pattern search needs.
struct SavedShot: Equatable {
    let time: Double  // seconds into the session
    let zone: Zone
    let made: Bool
    var x: Double?  // court feet, nil when the shooter was not found
    var y: Double?
    var knee: FormReading?
    var elbow: FormReading?
}

/// Something the player's own shots say about how they play.
/// Port of prototype/shotvision/insights.py. Change Python first.
struct Pattern: Equatable {
    enum Kind: String { case spot, late, quick, change, balance }
    enum Side: String { case left, center, right }

    let kind: Kind
    var zone: Zone?
    var side: Side?
    let makes, attempts: Int
    /// Makes the player's other shots predict.
    let expected: Double
    /// Noise units; negative is worse than usual.
    let z: Double

    var isWeakness: Bool { kind == .balance || z < 0 }
}

extension Pattern {
    /// `sessions` is oldest first. The strongest pattern comes first.
    static func find(in sessions: [[SavedShot]], settings: PipelineConfig.InsightSettings) -> [Pattern] {
        let sessions = sessions.map { withoutDoubles($0.sorted { $0.time < $1.time }, settings) }
            .filter { !$0.isEmpty }
        let shots = sessions.flatMap { $0 }
        var found: [Pattern?] = []

        func compare(_ kind: Kind, _ group: [SavedShot], _ others: [SavedShot],
                     zone: Zone? = nil, side: Side? = nil) -> Pattern? {
            var makes = 0, attempts = 0, expected = 0.0, variance = 0.0
            for zone in played {
                let mine = group.filter { $0.zone == zone }, rest = others.filter { $0.zone == zone }
                guard !mine.isEmpty, rest.count >= settings.min_attempts else { continue }
                let rate = Double(rest.filter(\.made).count + 1) / Double(rest.count + 2)
                let n = Double(mine.count)
                makes += mine.filter(\.made).count
                attempts += mine.count
                expected += n * rate
                // Luck in the group, plus not knowing the usual rate exactly.
                variance += rate * (1 - rate) * (n + n * n / Double(rest.count))
            }
            guard attempts >= settings.min_attempts else { return nil }
            let z = (Double(makes) - expected) / variance.squareRoot()
            guard abs(z) >= settings.min_z else { return nil }
            return Pattern(kind: kind, zone: zone, side: side, makes: makes, attempts: attempts,
                           expected: expected, z: z)
        }
        func compare(_ kind: Kind, _ chosen: [Bool], zone: Zone? = nil, side: Side? = nil) -> Pattern? {
            compare(kind, zip(shots, chosen).filter(\.1).map(\.0), zip(shots, chosen).filter { !$0.1 }.map(\.0),
                    zone: zone, side: side)
        }

        let sides = shots.map { Pattern.side(of: $0, settings: settings) }
        for zone in [Zone.midrange, .three] {
            for side in [Side.left, .center, .right] {
                found.append(compare(.spot, zip(shots, sides).map { $0.zone == zone && $1 == side },
                                     zone: zone, side: side))
            }
        }
        var late: [Bool] = [], quick: [Bool] = []
        for session in sessions {
            let start = session.count - Int(Double(session.count) * settings.late_fraction)
            for i in session.indices {
                late.append(i >= start)
                quick.append(i > 0 && session[i].time - session[i - 1].time < settings.quick_gap_s)
            }
        }
        found.append(compare(.late, late))
        found.append(compare(.quick, quick))
        if sessions.count > 1 {
            found.append(compare(.change, sessions.last!, sessions.dropLast().flatMap { $0 }))
        }
        var patterns = found.compactMap { $0 }.sorted { abs($0.z) > abs($1.z) }

        // Not a make rate, so it has no noise score and goes last.
        let known = shots.filter { played.contains($0.zone) }
        if known.count >= settings.balance_min_shots {
            for zone in played {
                let group = known.filter { $0.zone == zone }
                if Double(group.count) < settings.balance_share * Double(known.count) {
                    patterns.append(Pattern(kind: .balance, zone: zone, makes: group.filter(\.made).count,
                                            attempts: group.count, expected: 0, z: 0))
                }
            }
        }
        return patterns
    }

    /// Two shots this close are one shot counted twice. Which result is right is unknown,
    /// so neither is used. The totals elsewhere still include both.
    static func withoutDoubles(_ session: [SavedShot], _ settings: PipelineConfig.InsightSettings) -> [SavedShot] {
        session.indices.filter { i in
            (i == 0 || session[i].time - session[i - 1].time >= settings.double_count_s)
                && (i == session.count - 1 || session[i + 1].time - session[i].time >= settings.double_count_s)
        }.map { session[$0] }
    }

    private static let played: [Zone] = [.layup, .midrange, .three]

    /// As seen facing the hoop. Nil near the rim or if the spot is unknown.
    static func side(of shot: SavedShot, settings: PipelineConfig.InsightSettings) -> Side? {
        guard let x = shot.x, let y = shot.y, shot.zone == .midrange || shot.zone == .three else { return nil }
        let angle = atan2(x, y) * 180 / .pi  // 0 is straight in front of the rim
        if abs(angle) <= settings.side_angle_deg { return .center }
        return angle > 0 ? .right : .left
    }
}

// MARK: - Words

extension Pattern {
    private var shotName: String {
        switch zone {
        case .layup: "layups"
        case .midrange: "midrange shots"
        case .three: "threes"
        default: "shots"
        }
    }
    private var place: String {
        switch side {
        case .left: "\(shotName) from the left"
        case .right: "\(shotName) from the right"
        case .center: "\(shotName) from straight on"
        case nil: shotName
        }
    }

    var title: String {
        switch kind {
        case .spot: (isWeakness ? "Cold: " : "Hot: ") + place
        case .late: isWeakness ? "You fade late" : "You finish strong"
        case .quick: isWeakness ? "Quick shots cost you" : "Quick shots suit you"
        case .change: isWeakness ? "Down from your usual" : "Up from your usual"
        case .balance: "You rarely shoot \(shotName)"
        }
    }

    var detail: String {
        if kind == .balance { return attempts == 0 ? "None of your recent shots." : "Only \(attempts) of your recent shots." }
        let group = switch kind {
        case .late: " in the last third of your sessions"
        case .quick: " taken right after another shot"
        case .change: " last session"
        default: ""
        }
        return "Made \(makes) of \(attempts)\(group). Your other shots suggest about \(Int(expected.rounded()))."
    }

    var symbol: String {
        switch kind {
        case .spot: isWeakness ? "snowflake" : "flame.fill"
        case .late: "battery.25percent"
        case .quick: "timer"
        case .change: isWeakness ? "arrow.down.right" : "arrow.up.right"
        case .balance: "scalemass"
        }
    }
}

extension SessionRecord {
    var savedShots: [SavedShot] {
        let hand = UserDefaults.standard.string(forKey: ShootingHand.key)
        return shots.map { SavedShot(time: $0.releaseTime, zone: Zone(rawValue: $0.zone) ?? .unknown,
                              made: $0.result == ShotResult.make.rawValue, x: $0.courtX, y: $0.courtY,
                              knee: FormReading($0.kneeBend, $0.kneeGap), // The other arm's elbow says nothing about the shot.
                              elbow: $0.formHand == hand ? FormReading($0.elbowBend, $0.elbowGap) : nil) }
    }
}

extension Pattern {
    /// Only recent sessions: a habit from months ago may be gone.
    static func find(in records: [SessionRecord]) -> [Pattern] {
        find(in: records.sorted { $0.date < $1.date }.suffix(10).map(\.savedShots),
             settings: PipelineConfig.bundled().insights)
    }
}
