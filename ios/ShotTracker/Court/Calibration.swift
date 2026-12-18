import CoreGraphics

struct Rim: Equatable {
    let left: CGPoint
    let right: CGPoint
    var center: CGPoint { CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2) }
    var width: Double { abs(right.x - left.x) }
}

/// Points are in image pixels. Encodes to the JSON that prototype/run_pipeline.py reads.
struct Calibration: Codable {
    let courtType: CourtType
    let paint: [[Double]]
    let rimLeft: [Double]
    let rimRight: [Double]

    enum CodingKeys: String, CodingKey {
        case courtType = "court_type", paint, rimLeft = "rim_left", rimRight = "rim_right"
    }

    var rim: Rim {
        let edges = [rimLeft, rimRight].map { CGPoint(x: $0[0], y: $0[1]) }.sorted { $0.x < $1.x }
        return Rim(left: edges[0], right: edges[1])
    }

    /// The same calibration after the picture has moved by `offset` pixels.
    func shifted(by offset: CGVector) -> Calibration {
        func move(_ p: [Double]) -> CGPoint { CGPoint(x: p[0] + offset.dx, y: p[1] + offset.dy) }
        return Calibration(courtType: courtType, paint: paint.map(move),
                           rimLeft: move(rimLeft), rimRight: move(rimRight))
    }

    var toCourt: Homography? {
        Homography(from: paint.map { CGPoint(x: $0[0], y: $0[1]) },
                   to: CourtGeometry.paintCorners(courtType))
    }

    var isValid: Bool { rim.width >= 4 && toCourt != nil }

    init(courtType: CourtType, paint: [CGPoint], rimLeft: CGPoint, rimRight: CGPoint) {
        self.courtType = courtType
        self.paint = paint.map { [Double($0.x), Double($0.y)] }
        self.rimLeft = [Double(rimLeft.x), Double(rimLeft.y)]
        self.rimRight = [Double(rimRight.x), Double(rimRight.y)]
    }
}
