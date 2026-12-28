// Body poses for a clip, using the same Vision request as the app.
// usage: swift tools/extract_poses.swift clip.mov data/output/poses.json
import AVFoundation
import Vision

let args = CommandLine.arguments
guard args.count == 3 else { fatalError("usage: extract_poses.swift <video> <out.json>") }

let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
guard let track = try await asset.loadTracks(withMediaType: .video).first else { fatalError("no video track") }
let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
// OpenCV applies the rotation flag, so report poses in the same upright frame.
let orientation: CGImagePropertyOrientation
switch (transform.a, transform.b) {
case (-1, _): orientation = .down
case (_, 1): orientation = .right
case (_, -1): orientation = .left
default: orientation = .up
}
let swapped = orientation == .right || orientation == .left
let width = swapped ? size.height : size.width
let height = swapped ? size.width : size.height

let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(output)
reader.startReading()

let joints: [String: VNHumanBodyPoseObservation.JointName] = [
    "left_shoulder": .leftShoulder, "right_shoulder": .rightShoulder,
    "left_elbow": .leftElbow, "right_elbow": .rightElbow, "left_wrist": .leftWrist, "right_wrist": .rightWrist,
    "left_hip": .leftHip, "right_hip": .rightHip, "left_knee": .leftKnee, "right_knee": .rightKnee,
    "left_ankle": .leftAnkle, "right_ankle": .rightAnkle]
var frames: [[String: Any]] = []
var index = 0
var first: Double?
while let sample = output.copyNextSampleBuffer() {
    defer { index += 1 }
    let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
    if first == nil { first = pts }
    guard index % 2 == 0, let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    let request = VNDetectHumanBodyPoseRequest()
    try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation).perform([request])
    let people: [[String: Any]] = try (request.results ?? []).compactMap { observation in
        let points = try observation.recognizedPoints(.all).filter { $0.value.confidence > 0.3 }
        guard !points.isEmpty else { return nil }
        let pixel = { (p: VNRecognizedPoint) in [p.location.x * width, (1 - p.location.y) * height] }
        let all = points.values.map(pixel)
        let xs = all.map { $0[0] }, ys = all.map { $0[1] }
        let named = Dictionary(uniqueKeysWithValues: joints.compactMap { name, joint in
            points[joint].map { (name, pixel($0)) }
        })
        return ["box": [xs.min()!, ys.min()!, xs.max()!, ys.max()!],
                "joints": named,
                "hands": [points[.leftWrist], points[.rightWrist]].compactMap { $0.map(pixel) },
                "ankles": [points[.leftAnkle], points[.rightAnkle]].compactMap { $0.map(pixel) }]
    }
    frames.append(["t": pts - first!, "people": people])
}
guard reader.status == .completed else { fatalError("read failed: \(String(describing: reader.error))") }
let out = URL(fileURLWithPath: args[2])
try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
try JSONSerialization.data(withJSONObject: ["frames": frames]).write(to: out)
print("\(frames.count) frames -> \(out.path)")
