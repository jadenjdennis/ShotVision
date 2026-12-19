import CoreGraphics
import Foundation

/// Port of prototype/shotvision/shots.py. Change Python first, then regenerate the fixtures.
struct ShotEngine {
    private struct Frame {
        let time: Double
        let ball: CGPoint?
        let people: [Person]
    }
    private struct Attempt {
        let start: Double
        var last: CGPoint
        var crossing: Double?
        var leftNet = false
        var below = false
    }

    let settings: PipelineConfig.ShotSettings
    let rim: Rim
    private var history: [Frame] = []
    private var attempt: Attempt?
    private var blockedUntil = -Double.infinity
    private var armed = true  // false until the ball drops below the rim again

    init(settings: PipelineConfig.ShotSettings, rim: Rim) {
        self.settings = settings
        self.rim = rim
    }

    private var resolveY: Double { rim.center.y + settings.resolve_below_rim_widths * rim.width }

    mutating func update(time: Double, ball: CGPoint?, people: [Person]) -> ShotEvent? {
        let keep = settings.release_lookback_s + settings.attempt_timeout_s
        history.append(Frame(time: time, ball: ball, people: people))
        history.removeFirst(history.firstIndex { time - $0.time <= keep } ?? 0)

        if let ball, ball.y > resolveY, attempt == nil { armed = true }

        if attempt == nil {
            if let ball, armed, time >= blockedUntil { maybeStart(time: time, ball: ball) }
            return nil
        }
        return advance(time: time, ball: ball)
    }

    private func inZone(_ ball: CGPoint) -> Bool {
        let (w, c) = (rim.width, rim.center)
        return abs(ball.x - c.x) <= settings.zone_half_width_rim_widths * w
            && ball.y >= c.y - settings.zone_above_rim_widths * w && ball.y < c.y
    }

    private mutating func maybeStart(time: Double, ball: CGPoint) {
        guard inZone(ball) else { return }
        let low = rim.center.y + settings.rise_from_below_rim_widths * rim.width
        let rose = history.contains { frame in
            guard let b = frame.ball else { return false }
            return b.y >= low && time - frame.time <= settings.rise_window_s
        }
        if rose { attempt = Attempt(start: time, last: ball) }
    }

    private mutating func advance(time: Double, ball: CGPoint?) -> ShotEvent? {
        guard var current = attempt else { return nil }
        let (w, c) = (rim.width, rim.center)
        if let ball {
            let previous = current.last
            if previous.y < c.y, c.y <= ball.y {  // crossed rim height going down
                let fraction = (c.y - previous.y) / (ball.y - previous.y)
                current.crossing = previous.x + fraction * (ball.x - previous.x)
                current.leftNet = false
            } else if ball.y < c.y, c.y <= previous.y {  // bounced back up
                current.crossing = nil
            }
            if current.crossing != nil, ball.y >= c.y {
                if abs(ball.x - c.x) > settings.net_half_width_rim_widths * w {
                    current.leftNet = true
                } else {
                    current.below = true
                }
            }
            current.last = ball
            attempt = current
            if ball.y > resolveY { return resolve(time: time) }
        }
        attempt = current
        if time - current.start > settings.attempt_timeout_s { return resolve(time: time) }
        return nil
    }

    private mutating func resolve(time: Double) -> ShotEvent? {
        guard let done = attempt else { return nil }
        attempt = nil
        blockedUntil = time + settings.cooldown_s
        armed = done.last.y > resolveY

        let halfSpan = settings.make_span_fraction * rim.width / 2
        let made = done.crossing.map { abs($0 - rim.center.x) <= halfSpan && !done.leftNet } ?? false
        let confidence: Double
        if let crossing = done.crossing {
            let offset = abs(crossing - rim.center.x)
            if made {
                confidence = done.below ? 0.55 + 0.4 * (1 - offset / halfSpan) : 0.4
            } else {
                confidence = min(0.95, max(0.5, offset / rim.width))
            }
        } else {
            confidence = 0.6  // never seen coming down through rim height
        }

        let (releaseTime, feet) = release(start: done.start)
        return ShotEvent(releaseTime: releaseTime, resolvedTime: time,
                         result: made ? .make : .miss,
                         confidence: (confidence * 1000).rounded() / 1000, feet: feet)
    }

    /// Last moment before the rim that someone had the ball, and their feet.
    private func release(start: Double) -> (Double, CGPoint?) {
        let limit = settings.hand_distance_rim_widths * rim.width
        let frames = history.filter { $0.time <= start && start - $0.time <= settings.release_lookback_s }
        for frame in frames.reversed() {
            guard let ball = frame.ball, !frame.people.isEmpty else { continue }
            let nearest = frame.people.min { Self.reach($0, ball) < Self.reach($1, ball) }!
            if Self.reach(nearest, ball) <= limit { return (frame.time, Self.feet(nearest)) }
        }
        // No one near the ball: take the lowest ball position of the rise.
        var lowest: (time: Double, y: Double)?
        for frame in frames {
            if let ball = frame.ball, ball.y > rim.center.y, ball.y > (lowest?.y ?? -.infinity) {
                lowest = (frame.time, ball.y)
            }
        }
        return (lowest?.time ?? start, nil)
    }

    private static func reach(_ person: Person, _ ball: CGPoint) -> Double {
        if !person.hands.isEmpty {
            return person.hands.map { hypot($0.x - ball.x, $0.y - ball.y) }.min()!
        }
        let box = person.box
        return hypot(max(box.minX - ball.x, 0, ball.x - box.maxX),
                     max(box.minY - ball.y, 0, ball.y - box.maxY))
    }

    private static func feet(_ person: Person) -> CGPoint {
        guard !person.ankles.isEmpty else { return CGPoint(x: person.box.midX, y: person.box.maxY) }
        let n = Double(person.ankles.count)
        return CGPoint(x: person.ankles.reduce(0) { $0 + $1.x } / n,
                       y: person.ankles.reduce(0) { $0 + $1.y } / n)
    }
}
