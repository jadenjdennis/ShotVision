import Foundation

/// Checks on the model's words before the player sees them.
enum CoachGuard {
    static let wordLimit = 90

    /// Removes sentences that give the player a shooting figure the app never counted.
    /// General numbers (sets, distances, rules) pass. It goes by wording, so it is not perfect.
    static func withoutInventedStats(_ text: String, known: String) -> String {
        var kept = ""
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let sentence, !inventsStats(sentence, known: known) { kept += sentence }
        }
        return kept.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func inventsStats(_ sentence: String, known: String) -> Bool {
        let said = sentence.lowercased()
        // About the player, and not a target to aim for.
        guard said.contains(/\b(you|your|you're|you've)\b/),
              !said.contains(/\b(aim|goal|target|try|until|once you|when you can|at least|should|if you)\b/) else { return false }
        // A figure given for a spot must be that spot's: facts read "threes from the left: made 7 of 33".
        let lines = known.lowercased().split(separator: "\n").map(String.init)
        let named = lines.filter { line in
            line.split(separator: ":").first.map { line.contains(":") && said.contains($0) } ?? false
        }
        return !figures(said).isSubset(of: figures((named.isEmpty ? lines : named).joined(separator: "\n")))
    }

    /// Shooting figures only: "7 of 33", "21%", "made 7", "12 attempts".
    private static func figures(_ text: String) -> Set<String> {
        var found: Set<String> = []
        for m in text.matches(of: /(\d+)\s*(?:of|for|out of|\/)\s*(\d+)/) {
            found.insert("\(m.1) of \(m.2)")
            found.insert("\(m.1) makes")
            found.insert("\(m.2) attempts")
        }
        for m in text.matches(of: /(\d+(?:\.\d+)?)\s*(?:%|percent)/) { found.insert("\(m.1)%") }
        for m in text.matches(of: /\b(?:made|hit|sank|missed)\s+(\d+)\b(?!\s*(?:%|percent))/) { found.insert("\(m.1) makes") }
        for m in text.matches(of: /(\d+(?:\.\d+)?)\s*points (?:per|a) shot/) { found.insert("\(m.1) points") }
        return found
    }

    /// Whole sentences up to the limit, so a long answer never fills the screen.
    static func short(_ text: String, limit: Int = wordLimit) -> String {
        var kept = "", words = 0
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, stop in
            guard let sentence else { return }
            words += sentence.split(whereSeparator: \.isWhitespace).count
            if words > limit && !kept.isEmpty { stop = true } else { kept += sentence }
        }
        let all = kept.split(whereSeparator: \.isWhitespace)
        let result = all.count > limit ? all.prefix(limit).joined(separator: " ") + "…" : kept
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The model sometimes writes Markdown, which would show, and be read out, as symbols.
    static func plain(_ text: String) -> String {
        text.replacing(/\*+|`+/, with: "").replacing(/(?m)^\s*(?:#+|[-•])\s+/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
