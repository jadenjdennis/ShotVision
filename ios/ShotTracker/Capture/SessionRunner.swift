import AVFoundation
import Observation
import UIKit

/// Glue for one session: camera -> recorder and, when idle, -> pipeline.
/// Stale frames are dropped, never queued.
@Observable
final class SessionRunner: @unchecked Sendable {
    struct Live {
        var ball: CGPoint?
        var ballRadius = 0.0
        var trail: [CGPoint] = []
        var shots: [ShotEvent] = []
        var fps = 0.0
        var warning: String?
        var thermal: String?
        var calibration: Calibration?
        var elapsed = 0.0
    }

    var live = Live()  // main thread only
    let detectorName: String
    let videoURL: URL
    /// As tapped; `live.calibration` holds the version realigned after recording starts.
    let calibration: Calibration

    private let camera: CameraController
    private let writeQueue = DispatchQueue(label: "shottracker.write")
    private let visionQueue = DispatchQueue(label: "shottracker.vision", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false
    private var recorder: VideoRecorder?
    private var startTime: CMTime?

    // Touched only on visionQueue.
    private var pipeline: ShotPipeline
    private let detector: BallDetecting
    private var bump: BumpDetector?
    private let config: PipelineConfig
    private var aligned = false
    private var people: [Person] = []
    private var processed = 0
    private var skip = false
    private var recent: [Double] = []
    private var state = Live()

    init?(camera: CameraController, config: PipelineConfig, calibration: Calibration,
          reference: CVPixelBuffer, videoURL: URL) {
        guard let pipeline = ShotPipeline(config: config, calibration: calibration),
              let recorder = try? VideoRecorder(url: videoURL, size: reference.pixelSize) else { return nil }
        self.camera = camera
        self.calibration = calibration
        self.config = config
        self.videoURL = videoURL
        self.pipeline = pipeline
        self.recorder = recorder
        detector = BallDetectorFactory.make(config: config, rim: calibration.rim)
        detectorName = detector.name
        bump = BumpDetector(settings: config.bump, rim: calibration.rim, buffer: reference)
        state.calibration = calibration
    }

    func start() {
        camera.onFrame = { [weak self] buffer, time in self?.receive(buffer, time) }
    }

    /// Stops the session and returns the shots, the calibration used and whether the video
    /// was saved.
    func stop() async -> (shots: [ShotEvent], calibration: Calibration, videoSaved: Bool) {
        camera.onFrame = nil
        let (shots, used) = await withCheckedContinuation { done in
            visionQueue.async {
                done.resume(returning: (self.state.shots, self.state.calibration ?? self.calibration))
            }
        }
        let recorder = writeQueue.sync { () -> VideoRecorder? in
            defer { self.recorder = nil }
            return self.recorder
        }
        return (shots, used, await recorder?.finish() ?? false)
    }

    private func receive(_ buffer: CVPixelBuffer, _ time: CMTime) {
        if startTime == nil { startTime = time }
        let seconds = CMTimeSubtract(time, startTime!).seconds
        writeQueue.async { self.recorder?.append(buffer, at: time) }

        lock.lock()
        let skipFrame = busy
        busy = true
        lock.unlock()
        guard !skipFrame else { return }
        visionQueue.async {
            self.process(buffer, seconds)
            self.lock.lock()
            self.busy = false
            self.lock.unlock()
        }
    }

    private func process(_ buffer: CVPixelBuffer, _ time: Double) {
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal == .critical {
            state.thermal = "Phone too hot: live tracking stopped, still recording."
            state.ball = nil
            publish()
            return
        }
        if thermal == .serious {
            state.thermal = "Phone hot: tracking at half rate."
            skip.toggle()
            if skip { return }
        } else {
            state.thermal = nil
        }

        processed += 1
        state.elapsed = time
        if !aligned, time >= config.bump.settle_s { align(buffer) }
        if processed % 2 == 1 { people = PoseDetector.people(in: buffer) }
        let (ball, shot) = pipeline.process(time: time, detections: detector.detect(buffer), people: people)

        state.ball = ball?.position
        state.ballRadius = ball?.radius ?? 0
        if thermal == .serious {
            state.trail = []
        } else if let position = ball?.position {
            state.trail = Array((state.trail + [position]).suffix(20))
        } else if !state.trail.isEmpty {
            state.trail.removeFirst()
        }
        if let shot { state.shots.append(shot) }
        if aligned, let moved = bump?.check(time: time, buffer: buffer) {
            state.warning = moved ? "Phone moved. Stop and calibrate again." : nil
        }
        recent = (recent + [time]).filter { time - $0 <= 2 }
        if let first = recent.first, time > first { state.fps = Double(recent.count - 1) / (time - first) }
        publish()
    }

    /// Tapping the screen to calibrate can nudge a propped phone. Once it has settled,
    /// line the calibration up with what the camera sees now.
    private func align(_ buffer: CVPixelBuffer) {
        aligned = true
        guard let offset = bump?.shift(of: buffer), offset != .zero else { return }
        let moved = calibration.shifted(by: offset)
        guard let rebuilt = ShotPipeline(config: config, calibration: moved) else { return }
        pipeline = rebuilt
        state.calibration = moved
        bump = BumpDetector(settings: config.bump, rim: moved.rim, buffer: buffer)
    }

    private func publish() {
        let snapshot = state
        DispatchQueue.main.async { self.live = snapshot }
    }
}
