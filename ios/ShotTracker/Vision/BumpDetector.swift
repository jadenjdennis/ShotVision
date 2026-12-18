import CoreVideo
import Foundation

/// Warns if the background around the backboard stays different from calibration.
struct BumpDetector {
    let settings: PipelineConfig.BumpSettings
    let region: CGRect
    let reference: [Double]
    private var lastCheck = -Double.infinity
    private var strikes = 0

    init?(settings: PipelineConfig.BumpSettings, rim: Rim, buffer: CVPixelBuffer) {
        self.settings = settings
        region = CGRect(x: rim.center.x - rim.width, y: rim.center.y - rim.width * 1.5,
                        width: rim.width * 2, height: rim.width)
        guard let patch = Self.patch(buffer, region) else { return nil }
        reference = patch
    }

    /// Returns true once the phone appears to have moved.
    mutating func check(time: Double, buffer: CVPixelBuffer) -> Bool {
        guard time - lastCheck >= settings.check_interval_s else { return strikes >= settings.consecutive }
        lastCheck = time
        guard let patch = Self.patch(buffer, region) else { return false }
        let difference = zip(patch, reference).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(patch.count)
        strikes = difference > settings.max_difference ? strikes + 1 : 0
        return strikes >= settings.consecutive
    }

    /// How far the backboard has moved from where it was tapped, searched within `limit`
    /// pixels. Translation only, which is enough for a small nudge. Nil if not found.
    func shift(of buffer: CVPixelBuffer, limit: Int = 40) -> CGVector? {
        func difference(_ dx: Int, _ dy: Int) -> Double {
            guard let patch = Self.patch(buffer, region.offsetBy(dx: Double(dx), dy: Double(dy)))
            else { return .infinity }
            return zip(patch, reference).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(patch.count)
        }
        var best = (dx: 0, dy: 0, value: difference(0, 0))
        for dy in stride(from: -limit, through: limit, by: 2) {
            for dx in stride(from: -limit, through: limit, by: 2) {
                let value = difference(dx, dy)
                if value < best.value * 0.9 { best = (dx, dy, value) }  // favour not moving
            }
        }
        return best.value <= settings.max_difference ? CGVector(dx: best.dx, dy: best.dy) : nil
    }

    /// 32x16 grey samples with the mean removed, so light changes do not count.
    private static func patch(_ buffer: CVPixelBuffer, _ region: CGRect) -> [Double]? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        var values: [Double] = []
        for row in 0..<16 {
            for column in 0..<32 {
                let x = min(max(Int(region.minX + region.width * Double(column) / 31), 0), width - 1)
                let y = min(max(Int(region.minY + region.height * Double(row) / 15), 0), height - 1)
                let p = pixels + y * stride + x * 4
                values.append(Double(Int(p[0]) + Int(p[1]) + Int(p[2])) / 3)
            }
        }
        let mean = values.reduce(0, +) / Double(values.count)
        return values.map { $0 - mean }
    }
}
