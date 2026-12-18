import Foundation

/// The subset of config/pipeline.json the app uses.
struct PipelineConfig: Decodable {
    struct CourtSettings: Decodable { let layup_radius_ft, line_flag_ft: Double }
    struct DetectorSettings: Decodable {
        let min_confidence: Double
        let hsv_low, hsv_high: [Int]
        let min_radius_rim_widths, max_radius_rim_widths, min_circularity: Double
        let motion_threshold: Int
    }
    struct TrackerSettings: Decodable {
        let max_gap_s, gate_rim_widths, gate_speed_rim_widths_per_s, process_noise, measurement_noise: Double
    }
    struct ShotSettings: Decodable {
        let zone_half_width_rim_widths, zone_above_rim_widths, rise_from_below_rim_widths: Double
        let rise_window_s, make_span_fraction, net_half_width_rim_widths, resolve_below_rim_widths: Double
        let attempt_timeout_s, cooldown_s, hand_distance_rim_widths, release_lookback_s: Double
    }
    struct BumpSettings: Decodable {
        let check_interval_s, max_difference, settle_s: Double
        let consecutive: Int
    }

    let court: CourtSettings
    let detector: DetectorSettings
    let tracker: TrackerSettings
    let shot: ShotSettings
    let bump: BumpSettings

    static func bundled() -> PipelineConfig {
        // A missing or bad config is a build error, not something to recover from.
        let url = Bundle.main.url(forResource: "pipeline", withExtension: "json")!
        return try! JSONDecoder().decode(PipelineConfig.self, from: Data(contentsOf: url))
    }
}
