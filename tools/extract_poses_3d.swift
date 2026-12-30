// 3D body joints around each shot, for checking form measurements.
// usage: swift tools/extract_poses_3d.swift clip.mov windows.json out.json
// windows.json: [{"release": seconds, "box": [left, top, right, bottom]}] in upright pixels
import AVFoundation
import Vision
import simd

struct Window: Decodable { let release: Double; let box: [Double] }
let args = CommandLine.arguments
guard args.count == 4 else { fatalError("usage: extract_poses_3d.swift <video> <windows.json> <out.json>") }
let windows = try JSONDecoder().decode([Window].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
guard let track = try await asset.loadTracks(withMediaType: .video).first else { fatalError("no video track") }
let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
let orientation: CGImagePropertyOrientation = switch (transform.a, transform.b) {
case (-1, _): .down
case (_, 1): .right
case (_, -1): .left
default: .up
}
let swapped = orientation == .right || orientation == .left
let width = swapped ? size.height : size.width, height = swapped ? size.width : size.height
let joints: [String: VNHumanBodyPose3DObservation.JointName] = [
    "left_shoulder": .leftShoulder, "right_shoulder": .rightShoulder, "left_elbow": .leftElbow,
    "right_elbow": .rightElbow, "left_wrist": .leftWrist, "right_wrist": .rightWrist, "left_hip": .leftHip,
    "right_hip": .rightHip, "left_knee": .leftKnee, "right_knee": .rightKnee, "left_ankle": .leftAnkle,
    "right_ankle": .rightAnkle]
var out: [[String: Any]] = []
for window in windows {
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.timeRange = CMTimeRange(start: CMTime(seconds: max(window.release - 1, 0), preferredTimescale: 600),
                                   duration: CMTime(seconds: 1.4, preferredTimescale: 600))
    reader.add(output)
    reader.startReading()
    let b = window.box
    let roi = CGRect(x: b[0] / width, y: 1 - b[3] / height, width: (b[2] - b[0]) / width, height: (b[3] - b[1]) / height)
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    var frames: [[String: Any]] = []
    while let sample = output.copyNextSampleBuffer() {
        guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
        let request = VNDetectHumanBodyPose3DRequest()
        request.regionOfInterest = roi
        try? VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation).perform([request])
        var named: [String: [Float]] = [:]
        if let body = request.results?.first {
            for (name, joint) in joints {
                if let p = try? body.recognizedPoint(joint) {
                    let c = p.position.columns.3
                    named[name] = [c.x, c.y, c.z]
                }
            }
        }
        frames.append(["t": CMSampleBufferGetPresentationTimeStamp(sample).seconds, "joints": named])
    }
    out.append(["release": window.release, "frames": frames])
}
try JSONSerialization.data(withJSONObject: out).write(to: URL(fileURLWithPath: args[3]))
print("\(out.count) shots")
