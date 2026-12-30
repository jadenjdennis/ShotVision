import Foundation

/// Short, checked notes on common topics. The phone's model is small and gets rules and technique
/// wrong from memory, so the notes that fit a question are put in front of it.
enum CoachNotes {
    private struct Note {
        let words: String  // a pattern, matched against whole lowercase words
        let text: String
    }

    static func matching(_ question: String, limit: Int = 3) -> [String] {
        let asked = question.lowercased()
        return notes.filter { note in
            guard let pattern = try? Regex("\\b(?:\(note.words))\\b") else { return false }
            return asked.contains(pattern)
        }.prefix(limit).map(\.text)
    }

    /// A note without its label, to be read as an answer.
    static func spoken(_ note: String) -> String {
        let words = note.split(separator: ": ", maxSplits: 1).last.map(String.init) ?? note
        return CoachGuard.short(words.prefix(1).uppercased() + words.dropFirst())
    }

    /// Every pattern must compile; checked by a test.
    static var patternsCompile: Bool { notes.allSatisfy { (try? Regex("\\b(?:\($0.words))\\b")) != nil } }

    // Most specific first: only a few are used.
    private static let notes: [Note] = [
        .init(words: "fiba|international|olympics?", text: "FIBA against NBA: FIBA plays four 10-minute quarters, the NBA four of 12. FIBA's three-point line is 22 feet 2 inches at the top, the NBA's 23.75 feet. Players foul out on 5 in FIBA and 6 in the NBA. In FIBA a ball sitting on the rim may be touched; in the NBA that is goaltending. Both use a 24-second shot clock."),
        .init(words: "two hands|two.?handed|both hands|one hand(?:ed)?", text: "Two-handed shot: it is allowed and common for young players who lack strength, but a one-handed shot with a guide hand is easier to keep straight and harder to block. Change over close to the rim, 3 sets of 10 a day, and move out only as strength allows."),
        .init(words: "crossovers?", text: "Crossover: sell a step one way with eyes and shoulders, then push the ball low, below the knees, across the body to the other hand, and explode off the outside foot past the defender. Drill alone: 3 sets of 20 in place, then 10 full-speed attacks at a cone or chair from each side."),
        .init(words: "flat|arc|arch", text: "Flat shot: usually too little leg drive, or pushing the ball forward instead of up. Bend the knees, finish with the elbow at about eye level, and hold the follow-through high. Drill: from 4 to 5 feet in front of the rim, one-handed, 3 sets of 10, dropping the ball in over the front of the rim."),
        .init(words: "left|right|sideways|drift\\w*", text: "Misses to one side: the elbow has flared out, the guide hand's thumb is pushing the ball, or the body is turning in the air. Keep the elbow under the ball, take the guide hand off without pushing, and land where you jumped from. Drill: one-handed form shots close in, 3 sets of 10, aiming for no miss left or right."),
        .init(words: "short|front rim|airball\\w*|air ball\\w*|tired|legs", text: "Misses short: the legs are doing too little, often when tired. Dip the ball and knees together and let the shot rise in one motion. Move in a step when tired rather than heaving."),
        .init(words: "long|back rim", text: "Misses long: too much arm and a flat path. Use more arc and the same soft finish each time."),
        .init(words: "elbow|form|technique|mechanics|release|follow.?through|wrist|guide hand|grip|curry\\w*|shooting hand", text: "Shooting form: feet about shoulder width and comfortable, ball on the finger pads and not the palm, elbow under the ball, guide hand only steadies the side, legs and arm rise together, wrist snaps down, hold the finish until the ball lands. Copy principles from a pro, like balance and a quick, repeatable release, not their exact style or range."),
        .init(words: "free.?throws?|foul shots?|foul line", text: "Free throws: same routine every time, for example three dribbles, a breath, eyes on the rim, shoot. The line is 15 feet from the backboard and a make is 1 point. Practice them tired, in pairs."),
        .init(words: "three.?pointers?|threes|3s|range|deep", text: "Shooting from farther: power comes from the legs and rhythm, not the arms. Only step back once the form holds up closer in."),
        .init(words: "three.?point line|how far|distance|court size|dimensions|how high|rim height", text: "Court sizes: the rim is 10 feet high. The three-point line is 23.75 feet from the rim in the NBA, 22 in its corners, and 19.75 in high school. The free-throw line is 15 feet from the backboard."),
        .init(words: "layups?|finish\\w*|lay.?ups?|euro.?step", text: "Layups: from the right, step right then left, jump off the left foot, and use the top corner of the painted square. Mirror it on the left. Mikan drill: alternate sides under the rim, 3 sets of 10."),
        .init(words: "pick.?and.?rolls?|pick n roll|ball screens?|screens?|pick and pop", text: "Pick and roll: a teammate of the ball handler stands still to block (screen) the ball handler's defender. The ball handler dribbles close past the screen, and the screener then turns and rolls to the basket for a pass. In a pick and pop the screener steps out to shoot instead. A moving screen is a foul."),
        .init(words: "(?:3|three).?seconds?|in the (?:key|paint|lane)", text: "Three-second rule: an offensive player may not stay in the key for more than three seconds in a row while their team has the ball in the frontcourt. Stepping fully out resets it. The other team gets the ball. The NBA also has a defensive version: a defender may not stay in the key for three seconds without closely guarding someone."),
        .init(words: "travel\\w*|steps|pivot\\w*", text: "Traveling: moving the pivot foot illegally while holding the ball. After gathering the ball a player may take two steps. When standing still, one foot is the pivot and must stay down until the ball is released on a dribble."),
        .init(words: "double.?dribbl\\w*|carry\\w*|palming", text: "Double dribble: dribbling with both hands at once, or dribbling again after stopping. A carry is letting the hand go under the ball and holding it during a dribble."),
        .init(words: "goaltend\\w*|charg\\w*|block\\w* foul|fouls?", text: "Fouls: a charge is an attacker running into a defender who already had legal position; a block is a defender who was still moving into the way. Goaltending is touching a shot on its way down or on the rim's cylinder. A player fouls out on 6 in the NBA and 5 in college, high school and FIBA."),
        .init(words: "dribbl\\w*|handles?|ball.?handling", text: "Dribbling: stay low, eyes up, use the finger pads, and pound the ball hard at or below the waist. A 20 minute session: 5 minutes of stationary pounds and crossovers with each hand, 5 minutes of between the legs and behind the back, 5 minutes of moves on the run at full speed, 5 minutes of moves ending in a layup or pull-up. Work the weak hand at least as much."),
        .init(words: "defen[cs]\\w*|guard\\w*|defend\\w*|faster than|steals?", text: "Guarding a quicker player: give an arm's length or a little more, stay low on the balls of the feet, watch their hips or chest and not the ball, slide without crossing the feet, and send them toward help or their weak hand. Drill: lane slides, 4 sets of 30 seconds."),
        .init(words: "rebound\\w*|box\\w* out", text: "Rebounding: when the shot goes up, find a body first, turn and hold them on your back, then go to the ball with two hands. Most misses from the side come off the far side."),
        .init(words: "pass\\w*|assists?|turnovers?", text: "Passing: step into it, aim for the teammate's hands away from the defender, and make the simple pass early. Chest pass in space, bounce pass past a defender's arms, overhead for distance."),
        .init(words: "zone|man.to.man|offen[cs]e|spacing|cuts?|cutting", text: "Offense: keep about 12 to 15 feet between teammates, move after passing, and cut when the defender turns their head. Against a zone, move the ball quickly and get it to the middle or the gaps between defenders."),
        .init(words: "jump\\w*|vertical|dunk\\w*|explosive\\w*|stronger|strength", text: "Jumping higher: build strength with squats, lunges and calf raises, 3 sets of 8 or so, twice a week, plus a few sets of 5 full-effort jumps with full rest. Rest at least a day between. It takes 6 to 8 weeks to notice."),
        .init(words: "eat\\w*|food|drink\\w*|water|hydrat\\w*|nutrition|meal", text: "Food: a normal meal with carbs and some protein 2 to 3 hours before playing, a small snack like a banana 30 to 60 minutes before, and water through the day and during breaks. Eat again within an hour or two after."),
        .init(words: "nervous|nerves|confiden\\w*|pressure|anxious|anxiety|slumps?|mental\\w*|choke|choking", text: "Nerves: they are normal, and they fade once play starts. Breathe out slowly before you catch or shoot, keep one short cue such as 'up and hold', judge yourself on taking good shots and not on makes, and start with an easy job like defense or a layup. Practice with something at stake."),
        .init(words: "warm.?up\\w*|stretch\\w*", text: "Warm-up: 5 minutes of light jogging, skips, lunges and slides, then close form shots, moving out a step at a time. Save long still stretches for afterwards."),
        .init(words: "how (?:often|many days)|days a week|every day|schedule|how long", text: "Practice amount: 3 to 5 short sessions a week beat one long one. 30 to 60 focused minutes is enough, with at least a day of rest or light work."),
        .init(words: "conditioning|stamina|endurance|cardio|sprints?", text: "Conditioning: short sprints suit basketball better than long runs. Sideline to sideline 17 times in about a minute is a classic, or 10 sprints with 30 seconds of rest."),
        .init(words: "most (?:career )?(?:threes|3s|three.?pointers)|all.?time|goat|record\\w*|most points", text: "Records: Stephen Curry has the most career threes in the NBA, having passed Ray Allen in 2021. LeBron James has the most career points, having passed Kareem Abdul-Jabbar in 2023. Wilt Chamberlain has the most points in a game, 100. Who is the greatest is opinion: Michael Jordan and LeBron James are the usual answers."),
        .init(words: "quarters?|shot clock|how long is|overtime|minutes in", text: "Time: an NBA game is four 12-minute quarters with a 24-second shot clock. High school quarters are 8 minutes. US men's college plays two 20-minute halves with a 30-second clock."),
        .init(words: "positions?|point guard|shooting guard|small forward|power forward|cent(?:er|re)", text: "Positions: point guard runs the offense, shooting guard scores from outside, small forward does a bit of everything, power forward plays inside and out, center protects the rim and rebounds."),
    ]
}
