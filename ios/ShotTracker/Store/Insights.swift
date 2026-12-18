import Foundation

/// What the welcome screen says about past sessions. Computed when shown, never stored.
struct Insights: Equatable {
    struct Session {
        let date: Date
        let shots: [(zone: String, result: String)]
    }

    var last: Stats?
    var lastDate: Date?
    /// Field-goal percentage of up to the last ten sessions, oldest first.
    var trend: [Int] = []
    /// Last session minus the average of up to five before it, in percentage points.
    var change: Int?
    var bestZone: (zone: Zone, stats: Stats)?

    /// Fewer attempts than this is not enough to call a zone the best one.
    static let zoneMinimum = 5

    init(_ sessions: [Session]) {
        // Sessions with no detected shots say nothing about the player.
        let played = sessions.filter { !$0.shots.isEmpty }.sorted { $0.date < $1.date }
        guard let newest = played.last else { return }
        last = Stats(newest.shots)
        lastDate = newest.date
        trend = played.suffix(10).compactMap { Stats($0.shots).percentage }
        let before = played.dropLast().suffix(5).compactMap { Stats($0.shots).percentage }
        if !before.isEmpty, let now = last?.percentage {
            change = now - Int((Double(before.reduce(0, +)) / Double(before.count)).rounded())
        }
        let all = played.flatMap(\.shots)
        bestZone = [Zone.layup, .midrange, .three]
            .map { (zone: $0, stats: Stats(all, zone: $0)) }
            .filter { $0.stats.attempts >= Self.zoneMinimum }
            .max { $0.stats.percentage! < $1.stats.percentage! }
    }

    static func == (a: Insights, b: Insights) -> Bool {
        a.last == b.last && a.lastDate == b.lastDate && a.trend == b.trend && a.change == b.change
            && a.bestZone?.zone == b.bestZone?.zone && a.bestZone?.stats == b.bestZone?.stats
    }
}

/// Only lines that can be traced to where the player said them. Keep it that way.
struct Quote {
    let text, player, source: String

    static let all = [
        Quote(text: "I\u{2019}ve failed over and over and over again in my life. And that is why I succeed.",
              player: "Michael Jordan", source: "Nike commercial, 1997"),
        Quote(text: "Limits, like fears, are often just an illusion.",
              player: "Michael Jordan", source: "Hall of Fame speech, 2009"),
        Quote(text: "Nothing is given. Everything is earned.",
              player: "LeBron James", source: "Sports Illustrated, 2014"),
        Quote(text: "There\u{2019}s no failure in sports.",
              player: "Giannis Antetokounmpo", source: "Press conference, 2023"),
    ]
}
