import AVFoundation
import CoreImage
import UIKit

/// Owns the capture session. Frames arrive on `queue`.
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "shottracker.capture")
    private let output = AVCaptureVideoDataOutput()
    private var configured = false
    /// Called on the capture queue with every frame.
    var onFrame: ((CVPixelBuffer, CMTime) -> Void)? {
        get { queue.sync { handler } }
        set { queue.sync { handler = newValue } }
    }
    private var handler: ((CVPixelBuffer, CMTime) -> Void)?

    enum CameraError: LocalizedError {
        case denied, unavailable
        var errorDescription: String? {
            switch self {
            case .denied: "Camera access is off. Turn it on in Settings."
            case .unavailable: "No usable camera. The Simulator has none; run on the iPhone."
            }
        }
    }

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw CameraError.denied }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.configure()
                    // Covers a preview attached before the camera was added.
                    self.session.connections.forEach(Self.setLandscape)
                    self.session.startRunning()
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async { self.session.stopRunning() }
    }

    private func configure() throws {
        guard !configured else { return }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera) else { throw CameraError.unavailable }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .hd1920x1080
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw CameraError.unavailable }
        session.addInput(input)
        session.addOutput(output)
        // 60 fps if the active format allows it.
        if camera.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.maxFrameRate >= 60 }),
           (try? camera.lockForConfiguration()) != nil {
            camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 60)
            camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 60)
            camera.unlockForConfiguration()
        }
        configured = true
    }

    /// The app is locked to landscape-right, the sensor's native orientation. Frames and
    /// preview each have their own connection, and both need this.
    static func setLandscape(_ connection: AVCaptureConnection) {
        if connection.isVideoRotationAngleSupported(0) { connection.videoRotationAngle = 0 }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        handler?(buffer, CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }
}

extension CVPixelBuffer {
    var image: UIImage? {
        let ci = CIImage(cvPixelBuffer: self)
        return CIContext().createCGImage(ci, from: ci.extent).map { UIImage(cgImage: $0) }
    }
    var pixelSize: CGSize {
        CGSize(width: CVPixelBufferGetWidth(self), height: CVPixelBufferGetHeight(self))
    }
}
