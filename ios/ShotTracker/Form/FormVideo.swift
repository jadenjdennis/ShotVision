import AVFoundation
import Vision
import simd

/// Reads the shooter's body around one shot from a saved session video.
enum FormVideo {
    private static let before = 1.0
    /// Around the player, in body heights. Frames take turns, because the joints move with the
    /// crop: the gap between the two halves then shows how far a reading can be trusted.
    private static let margins = [0.2, 0.4]
    /// The checks in Python used 30 frames a second; more only costs time.
    private static let frameGap = 1.0 / 32

    struct Reading {
        var knee, elbow: FormReading?
    }

    /// Throws if the video or Vision fails, so the shot can be tried again. Empty when the
    /// shooter cannot be followed.
    static func read(_ url: URL, release: Double, feet: CGPoint, hand: String) async throws -> Reading {
        var seen: [(time: Double, people: [Person])] = [], size = CGSize.zero
        try await eachFrame(url, around: release, until: 0.4, gap: 0.09) { buffer, time in
            size = buffer.pixelSize
            seen.append((time, PoseDetector.people(in: buffer)))
        }
        let boxes = follow(seen, feet: feet, release: release).map(\.box)
        guard let first = boxes.first else { return Reading() }
        let all = boxes.dropFirst().reduce(first) { $0.union($1) }
        let regions = margins.map { margin in
            let area = all.insetBy(dx: -margin * all.height, dy: -margin * all.height)
                .intersection(CGRect(origin: .zero, size: size))
            return CGRect(x: area.minX / size.width, y: 1 - area.maxY / size.height,
                          width: area.width / size.width, height: area.height / size.height)
        }

        var frames: [(time: Double, joints: Joints)] = []
        try await eachFrame(url, around: release, until: 0.05, gap: frameGap) { buffer, time in
            // Frames without a body stay in, so the two crops keep their turns.
            frames.append((time, try joints(in: buffer, region: regions[frames.count % 2])))
        }
        let form = FormMeasure.read(frames, release: release, hand: hand)
        return Reading(knee: form.knee, elbow: form.elbow)
    }

    private static func eachFrame(_ url: URL, around release: Double, until after: Double, gap: Double,
                                  _ body: (CVPixelBuffer, Double) throws -> Void) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        let start = max(release - before, 0)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                       end: CMTime(seconds: release + after, preferredTimescale: 600))
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        defer { reader.cancelReading() }
        var last = -Double.infinity
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            // A little slack: 30 fps frames are not exactly a 30th of a second apart.
            guard time - last >= gap - 0.002, let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            last = time
            try autoreleasepool { try body(buffer, time) }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadUnknown) }
    }

    private static let names: [(String, VNHumanBodyPose3DObservation.JointName)] = [
        ("left_shoulder", .leftShoulder), ("right_shoulder", .rightShoulder), ("left_elbow", .leftElbow),
        ("right_elbow", .rightElbow), ("left_wrist", .leftWrist), ("right_wrist", .rightWrist),
        ("left_hip", .leftHip), ("right_hip", .rightHip), ("left_knee", .leftKnee), ("right_knee", .rightKnee),
        ("left_ankle", .leftAnkle), ("right_ankle", .rightAnkle)]

    private static func joints(in buffer: CVPixelBuffer, region: CGRect) throws -> Joints {
        let request = VNDetectHumanBodyPose3DRequest()
        request.regionOfInterest = region
        try VNImageRequestHandler(cvPixelBuffer: buffer).perform([request])
        guard let body = request.results?.first else { return [:] }
        var out: Joints = [:]
        for (name, joint) in names {
            guard let point = try? body.recognizedPoint(joint) else { continue }
            let p = point.position.columns.3
            out[name] = SIMD3(Double(p.x), Double(p.y), Double(p.z))
        }
        return out
    }

    /// The same person through the window: nearest feet at the release, then nearest box.
    static func follow(_ frames: [(time: Double, people: [Person])], feet: CGPoint, release: Double) -> [Person] {
        func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
        func middle(_ p: Person) -> CGPoint { CGPoint(x: p.box.midX, y: p.box.midY) }
        func foot(_ p: Person) -> CGPoint { CGPoint(x: p.box.midX, y: p.box.maxY) }
        let seen = frames.filter { !$0.people.isEmpty }
        guard let start = seen.indices.min(by: { abs(seen[$0].time - release) < abs(seen[$1].time - release) }),
              let chosen = seen[start].people.min(by: { gap(foot($0), feet) < gap(foot($1), feet) }),
              gap(foot(chosen), feet) <= 0.5 * chosen.box.height else { return [] }
        var track = [chosen]
        for order in [Array(seen.indices.suffix(from: start + 1)), Array(seen.indices.prefix(start).reversed())] {
            var last = chosen
            for i in order {
                let person = seen[i].people.min { gap(middle($0), middle(last)) < gap(middle($1), middle(last)) }!
                guard gap(middle(person), middle(last)) <= 0.4 * last.box.height else { continue }
                track.append(person)
                last = person
            }
        }
        return track
    }
}
