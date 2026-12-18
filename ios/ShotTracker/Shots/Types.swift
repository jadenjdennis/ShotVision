import CoreGraphics

/// Image pixels, y growing downward.
struct Detection {
    let position: CGPoint
    let radius: Double
    let confidence: Double
}

struct Person {
    let box: CGRect
    var hands: [CGPoint] = []
    var ankles: [CGPoint] = []
}

enum ShotResult: String, Codable { case make, miss }

struct ShotEvent {
    let releaseTime: Double
    let resolvedTime: Double
    let result: ShotResult
    let confidence: Double
    let feet: CGPoint?
    var courtPoint: CGPoint?
    var zone: Zone = .unknown
    var nearLine = false
}
