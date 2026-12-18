import CoreGraphics

/// Detections -> tracker -> shot engine -> zone. No UI, camera or model code.
struct ShotPipeline {
    private var tracker: BallTracker
    private var engine: ShotEngine
    private let calibration: Calibration
    private let court: PipelineConfig.CourtSettings
    private let toCourt: Homography

    init?(config: PipelineConfig, calibration: Calibration) {
        guard calibration.isValid, let toCourt = calibration.toCourt else { return nil }
        self.calibration = calibration
        self.toCourt = toCourt
        court = config.court
        tracker = BallTracker(settings: config.tracker, rimWidth: calibration.rim.width)
        engine = ShotEngine(settings: config.shot, rim: calibration.rim)
    }

    mutating func process(time: Double, detections: [Detection],
                          people: [Person]) -> (ball: Detection?, shot: ShotEvent?) {
        let ball = tracker.update(time: time, detections: detections)
        var shot = engine.update(time: time, ball: ball?.position, people: people)
        if let feet = shot?.feet, let point = toCourt.project(feet) {
            let type = calibration.courtType
            shot?.courtPoint = point
            shot?.zone = CourtGeometry.zone(type, point, layupRadius: court.layup_radius_ft)
            shot?.nearLine = CourtGeometry.distanceToThreeLine(type, point) <= court.line_flag_ft
        }
        return (ball, shot)
    }
}
