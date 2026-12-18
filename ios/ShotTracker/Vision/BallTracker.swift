import CoreGraphics
import Foundation

/// Constant-velocity Kalman tracker. x and y are independent and share one
/// covariance, which is equivalent to the 4-state filter in tracker.py.
struct BallTracker {
    let settings: PipelineConfig.TrackerSettings
    let rimWidth: Double
    private var x = (p: 0.0, v: 0.0)
    private var y = (p: 0.0, v: 0.0)
    private var cov = (pp: 0.0, pv: 0.0, vv: 0.0)
    private var time: Double?
    private var lastSeen = 0.0

    init(settings: PipelineConfig.TrackerSettings, rimWidth: Double) {
        self.settings = settings
        self.rimWidth = rimWidth
    }

    mutating func update(time now: Double, detections: [Detection]) -> Detection? {
        if time != nil, now - lastSeen > settings.max_gap_s { time = nil }
        guard let previous = time else {
            guard let best = detections.max(by: { $0.confidence < $1.confidence }) else { return nil }
            x = (best.position.x, 0)
            y = (best.position.y, 0)
            cov = (settings.measurement_noise, 0, 1e6)
            time = now
            lastSeen = now
            return best
        }

        let dt = now - previous
        time = now
        let q = settings.process_noise
        x.p += x.v * dt
        y.p += y.v * dt
        cov = (cov.pp + 2 * dt * cov.pv + dt * dt * cov.vv + q * pow(dt, 4) / 4,
               cov.pv + dt * cov.vv + q * pow(dt, 3) / 2,
               cov.vv + q * dt * dt)

        // The gate widens with the time since the ball was last seen.
        var bestDistance = rimWidth * (settings.gate_rim_widths
            + settings.gate_speed_rim_widths_per_s * (now - lastSeen))
        var best: Detection?
        for d in detections {
            let distance = hypot(d.position.x - x.p, d.position.y - y.p)
            if distance <= bestDistance { (best, bestDistance) = (d, distance) }
        }
        guard let best else { return nil }

        let s = cov.pp + settings.measurement_noise
        let (kp, kv) = (cov.pp / s, cov.pv / s)
        let (ix, iy) = (best.position.x - x.p, best.position.y - y.p)
        x = (x.p + kp * ix, x.v + kv * ix)
        y = (y.p + kp * iy, y.v + kv * iy)
        cov = ((1 - kp) * cov.pp, (1 - kp) * cov.pv, cov.vv - kv * cov.pv)
        lastSeen = now
        return best
    }
}
