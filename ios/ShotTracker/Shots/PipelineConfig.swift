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

    struct SnapSettings: Decodable {
        let samples_per_curve, solver_steps: Int
        let search_radius_px: [Int]
        let half_widths_px, along_px: [Double]
        let min_contrast, outlier_px, tap_sigma_px, rim_sigma_px, rim_height_ft, focal_fraction: Double
        let on_line_px, beside_px: Int
        let min_support, max_move_px, max_tap_error_px: Double
        // Finding the court with no taps.
        let search_x_ft, search_distance_ft, search_height_ft: [Double]
        let assumed_lane_ft, circle_sigma_ft, grain_percentile: Double
        let min_find_support, sure_find_support, min_circle_depth_px: Double
        let refine_count: Int
    }

    struct InsightSettings: Decodable {
        let min_attempts, balance_min_shots: Int
        let min_z, side_angle_deg, late_fraction, quick_gap_s, double_count_s, balance_share: Double
    }

    struct FormSettings: Decodable {
        let spot_ft, min_t, max_gap_deg: Double
        let min_shots: Int
    }

    /// When the coach speaks during a session.
    struct LiveCoachSettings: Decodable {
        let min_gap_s, drop: Double
        let streak, cold, spot_shots, tally: Int
    }

    let court: CourtSettings
    let detector: DetectorSettings
    let tracker: TrackerSettings
    let shot: ShotSettings
    let bump: BumpSettings
    let snap: SnapSettings
    let insights: InsightSettings
    let form: FormSettings
    let live_coach: LiveCoachSettings

    static func bundled() -> PipelineConfig {
        // A missing or bad config is a build error, not something to recover from.
        let url = Bundle.main.url(forResource: "pipeline", withExtension: "json")!
        return try! JSONDecoder().decode(PipelineConfig.self, from: Data(contentsOf: url))
    }
}
