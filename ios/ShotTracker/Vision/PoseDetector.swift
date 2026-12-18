import CoreVideo
import Vision

enum PoseDetector {
    static func people(in buffer: CVPixelBuffer) -> [Person] {
        let width = Double(CVPixelBufferGetWidth(buffer))
        let height = Double(CVPixelBufferGetHeight(buffer))
        let request = VNDetectHumanBodyPoseRequest()
        try? VNImageRequestHandler(cvPixelBuffer: buffer).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let all = try? observation.recognizedPoints(.all) else { return nil }
            let points = all.filter { $0.value.confidence > 0.3 }
            guard !points.isEmpty else { return nil }
            func pixel(_ p: VNRecognizedPoint) -> CGPoint {
                CGPoint(x: p.location.x * width, y: (1 - p.location.y) * height)
            }
            let xs = points.values.map { pixel($0).x }, ys = points.values.map { pixel($0).y }
            return Person(
                box: CGRect(x: xs.min()!, y: ys.min()!,
                            width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!),
                hands: [points[.leftWrist], points[.rightWrist]].compactMap { $0.map(pixel) },
                ankles: [points[.leftAnkle], points[.rightAnkle]].compactMap { $0.map(pixel) })
        }
    }
}
