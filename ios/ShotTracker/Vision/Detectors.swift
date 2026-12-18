import CoreML
import CoreVideo
import Vision

protocol BallDetecting {
    var name: String { get }
    /// Positions are in pixels of the given BGRA buffer.
    func detect(_ buffer: CVPixelBuffer) -> [Detection]
}

enum BallDetectorFactory {
    /// Uses BallDetector.mlpackage if it was added to the app, else the colour baseline.
    static func make(config: PipelineConfig, rim: Rim) -> BallDetecting {
        CoreMLBallDetector(config: config, rim: rim)
            ?? ColorMotionDetector(settings: config.detector, rimWidth: rim.width)
    }
}

/// A full-frame pass plus a high-resolution pass around the rim.
final class CoreMLBallDetector: BallDetecting {
    let name = "Core ML"
    private let model: VNCoreMLModel
    private let rim: Rim
    private let minConfidence: Double
    private let labels: Set<String>

    init?(config: PipelineConfig, rim: Rim,
          labels: Set<String> = ["ball", "basketball", "sports ball"]) {
        guard let url = Bundle.main.url(forResource: "BallDetector", withExtension: "mlmodelc"),
              let model = try? VNCoreMLModel(for: MLModel(contentsOf: url)) else { return nil }
        self.model = model
        self.rim = rim
        self.labels = labels
        minConfidence = config.detector.min_confidence
    }

    func detect(_ buffer: CVPixelBuffer) -> [Detection] {
        let width = Double(CVPixelBufferGetWidth(buffer))
        let height = Double(CVPixelBufferGetHeight(buffer))
        let side = min(rim.width * 5, height)
        let crop = CGRect(x: max(0, min(rim.center.x - side / 2, width - side)),
                          y: max(0, min(rim.center.y - side / 2, height - side)),
                          width: side, height: side)
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        return [full, crop].flatMap { region in run(buffer, region: region, width: width, height: height) }
    }

    private func run(_ buffer: CVPixelBuffer, region: CGRect, width: Double, height: Double) -> [Detection] {
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFit
        // Vision's origin is bottom-left.
        request.regionOfInterest = CGRect(x: region.minX / width, y: 1 - region.maxY / height,
                                          width: region.width / width, height: region.height / height)
        try? VNImageRequestHandler(cvPixelBuffer: buffer).perform([request])
        let results = request.results as? [VNRecognizedObjectObservation] ?? []
        return results.compactMap { observation in
            guard let label = observation.labels.first,
                  self.labels.contains(label.identifier.lowercased()),
                  Double(observation.confidence) >= minConfidence else { return nil }
            let box = observation.boundingBox  // relative to the region of interest
            return Detection(
                position: CGPoint(x: region.minX + box.midX * region.width,
                                  y: region.minY + (1 - box.midY) * region.height),
                radius: max(box.width * region.width, box.height * region.height) / 2,
                confidence: Double(observation.confidence))
        }
    }
}

/// Baseline needing no model: orange, round and moving. Not accuracy-proven.
final class ColorMotionDetector: BallDetecting {
    let name = "Colour baseline"
    private let settings: PipelineConfig.DetectorSettings
    private let rimWidth: Double
    private var previous: [UInt8] = []
    private static let workingWidth = 640

    init(settings: PipelineConfig.DetectorSettings, rimWidth: Double) {
        self.settings = settings
        self.rimWidth = rimWidth
    }

    func detect(_ buffer: CVPixelBuffer) -> [Detection] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return [] }
        let sourceWidth = CVPixelBufferGetWidth(buffer), sourceHeight = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let scale = max(1, sourceWidth / Self.workingWidth)
        let width = sourceWidth / scale, height = sourceHeight / scale
        let pixels = base.assumingMemoryBound(to: UInt8.self)

        var gray = [UInt8](repeating: 0, count: width * height)
        var orange = [Bool](repeating: false, count: width * height)
        for row in 0..<height {
            for column in 0..<width {
                let p = pixels + row * scale * stride + column * scale * 4
                let (b, g, r) = (Int(p[0]), Int(p[1]), Int(p[2]))
                let index = row * width + column
                gray[index] = UInt8((r * 77 + g * 150 + b * 29) >> 8)
                orange[index] = isBallColor(r: r, g: g, b: b)
            }
        }
        let last = previous
        previous = gray
        guard last.count == gray.count else { return [] }

        // Connected orange regions.
        var found: [Detection] = []
        var stack: [Int] = []
        for start in 0..<orange.count where orange[start] {
            orange[start] = false
            stack = [start]
            var area = 0, moving = 0
            var (minX, maxX, minY, maxY) = (width, 0, height, 0)
            while let index = stack.popLast() {
                let (x, y) = (index % width, index / width)
                area += 1
                if abs(Int(gray[index]) - Int(last[index])) > settings.motion_threshold { moving += 1 }
                (minX, maxX, minY, maxY) = (min(minX, x), max(maxX, x), min(minY, y), max(maxY, y))
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where nx >= 0 && nx < width && ny >= 0 && ny < height && orange[ny * width + nx] {
                    orange[ny * width + nx] = false
                    stack.append(ny * width + nx)
                }
            }
            let diameter = Double(max(maxX - minX, maxY - minY) + 1)
            let radius = diameter / 2 * Double(scale)
            let circularity = Double(area) / (.pi * diameter * diameter / 4)
            guard radius >= settings.min_radius_rim_widths * rimWidth,
                  radius <= settings.max_radius_rim_widths * rimWidth,
                  circularity >= settings.min_circularity,
                  Double(moving) >= 0.15 * Double(area) else { continue }
            found.append(Detection(
                position: CGPoint(x: Double(minX + maxX + 1) / 2 * Double(scale),
                                  y: Double(minY + maxY + 1) / 2 * Double(scale)),
                radius: radius, confidence: min(circularity, 1)))
        }
        return found
    }

    /// Same HSV ranges as OpenCV (hue 0-180).
    private func isBallColor(r: Int, g: Int, b: Int) -> Bool {
        let high = max(r, g, b), low = min(r, g, b)
        guard high == r, high > low else { return false }  // orange hues are red-dominant
        let saturation = (high - low) * 255 / high
        var hue = 30 * (g - b) / (high - low)
        if hue < 0 { hue += 180 }
        let (from, to) = (settings.hsv_low, settings.hsv_high)
        return hue >= from[0] && hue <= to[0] && saturation >= from[1] && saturation <= to[1]
            && high >= from[2] && high <= to[2]
    }
}
