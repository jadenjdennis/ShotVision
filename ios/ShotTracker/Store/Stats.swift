/// Totals are computed from shot rows when shown, never stored.
struct Stats: Equatable {
    var attempts = 0
    var makes = 0
    var percentage: Int? { attempts == 0 ? nil : Int((Double(makes) / Double(attempts) * 100).rounded()) }
    var summary: String { percentage.map { "\(makes)/\(attempts)  \($0)%" } ?? "0/0" }

    init(_ shots: [(zone: String, result: String)], zone: Zone? = nil) {
        for shot in shots where zone == nil || shot.zone == zone?.rawValue {
            attempts += 1
            if shot.result == ShotResult.make.rawValue { makes += 1 }
        }
    }
}
