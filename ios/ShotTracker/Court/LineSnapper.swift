import CoreVideo
import Foundation

/// Calibration fitted as a real camera and refined onto the painted key.
/// Port of prototype/shotvision/snap.py. Change Python first.
struct LineSnapper {
    struct Result {
        /// Refined paint corners in image pixels, in tap order.
        let paint: [CGPoint]
        /// False when no matching paint was found and the fit comes from the taps alone.
        let snapped: Bool
    }

    let settings: PipelineConfig.SnapSettings
    let court: CourtType

    static let rimHalfWidth = 0.75
    var freeThrowY: Double { CourtGeometry.freeThrowFromBaseline - CourtGeometry.rimFromBaseline }
    var half: Double { court.paintWidth / 2 }

    /// `paint` are the four paint taps and `rim` the left and right rim taps. The two far
    /// paint taps may be wherever the lane lines stop. Returns nil if no camera explains them.
    func snap(_ buffer: CVPixelBuffer, paint: [CGPoint], rim: [CGPoint]) -> Result? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let image = Image(pixels: base.assumingMemoryBound(to: UInt8.self),
                          width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                          stride: CVPixelBufferGetBytesPerRow(buffer))
        let widthScale = Double(image.width) / 1920
        let fit = Fit(centre: CGPoint(x: Double(image.width) / 2, y: Double(image.height) / 2),
                      paint: paint, rim: rim, widthScale: widthScale)

        var state = fromTaps(fit)
        let corners = lanePoints(depth: state[7]).map { project(floorMatrix(state, fit), $0) }
        let errors = zip(corners + rimPoints(state, fit), paint + rim).map { distance($0, $1) }
        guard errors.max()! <= settings.max_tap_error_px * widthScale else { return nil }
        let fromTapsOnly = Result(paint: refined(state, fit), snapped: false)

        for radius in settings.search_radius_px {
            let found = matches(image, floorMatrix(state, fit), curves(depth: state[7], radius: state[8]),
                                radius: max(Int(Double(radius) * widthScale), 2))
            guard found.count >= settings.samples_per_curve else { return fromTapsOnly }
            state = solve(state, fit, found, steps: settings.solver_steps)
        }

        let painted = curves(depth: state[7], radius: state[8])
        let shares = support(image, floorMatrix(state, fit), painted)
        let corners2 = refined(state, fit)
        let moved = max(distance(corners2[2], paint[2]), distance(corners2[3], paint[3]))
        // Judged over all four curves together, since any one can be faint or in shade.
        // The circle must show.
        guard shares.reduce(0, +) / 4 >= settings.min_support, shares[3] >= settings.min_support,
              moved <= settings.max_move_px * widthScale else { return fromTapsOnly }
        return Result(paint: corners2, snapped: true)
    }

    // MARK: - Court model

    func curves(depth: Double, radius: Double = 6) -> [[CGPoint]] {
        let n = settings.samples_per_curve
        let steps = (0..<n).map { (Double($0) + 0.5) / Double(n) }
        let lane = steps.map { depth + (freeThrowY - depth) * $0 }
        return [lane.map { CGPoint(x: -half, y: $0) }, lane.map { CGPoint(x: half, y: $0) },
                steps.map { CGPoint(x: -half + 2 * half * $0, y: freeThrowY) },
                // 6 ft by the rules, though real paint is often a little off.
                steps.map { CGPoint(x: radius * cos(.pi * $0), y: freeThrowY + radius * sin(.pi * $0)) }]
    }

    func lanePoints(depth: Double) -> [CGPoint] {
        [CGPoint(x: -half, y: depth), CGPoint(x: half, y: depth),
         CGPoint(x: half, y: freeThrowY), CGPoint(x: -half, y: freeThrowY)]
    }

    // MARK: - Camera

    // State: rotation (3), translation (3), focal length in pixels, lane tap depth (ft),
    // free-throw circle radius (ft).
    // World axes are court x, court y and down, which makes them right handed.
    struct Fit {
        let centre: CGPoint
        let paint, rim: [CGPoint]
        let widthScale: Double
    }

    func rodrigues(_ state: [Double]) -> [[Double]] {
        let angle = (state[0] * state[0] + state[1] * state[1] + state[2] * state[2]).squareRoot()
        var r: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        if angle >= 1e-12 {
            let (x, y, z) = (state[0] / angle, state[1] / angle, state[2] / angle)
            let k: [[Double]] = [[0, -z, y], [z, 0, -x], [-y, x, 0]]
            for i in 0..<3 {
                for j in 0..<3 {
                    let squared = (0..<3).reduce(0) { $0 + k[i][$1] * k[$1][j] }
                    r[i][j] += sin(angle) * k[i][j] + (1 - cos(angle)) * squared
                }
            }
        }
        return r
    }

    /// The camera's rotation: the state's turn on top of a camera facing the basket.
    func rotation(_ state: [Double]) -> [[Double]] {
        rodrigues(state).map { [$0[0], -$0[2], $0[1]] }
    }

    /// 3x3 row-major matrix from court feet on the floor to image pixels.
    func floorMatrix(_ state: [Double], _ fit: Fit) -> [Double] {
        let r = rotation(state)
        let columns = [[r[0][0], r[1][0], r[2][0]], [r[0][1], r[1][1], r[2][1]],
                       [state[3], state[4], state[5]]]
        var m = [Double](repeating: 0, count: 9)
        for (j, c) in columns.enumerated() {
            m[j] = state[6] * c[0] + fit.centre.x * c[2]
            m[3 + j] = state[6] * c[1] + fit.centre.y * c[2]
            m[6 + j] = c[2]
        }
        return m.map { $0 / m[8] }
    }

    func project(_ m: [Double], _ p: CGPoint) -> CGPoint {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        return CGPoint(x: (m[0] * p.x + m[1] * p.y + m[2]) / w, y: (m[3] * p.x + m[4] * p.y + m[5]) / w)
    }

    func rimPoints(_ state: [Double], _ fit: Fit) -> [CGPoint] {
        let r = rotation(state)
        return [-Self.rimHalfWidth, Self.rimHalfWidth].map { side in
            let world = [side, 0, -settings.rim_height_ft]
            let c = (0..<3).map { i in
                r[i][0] * world[0] + r[i][1] * world[1] + r[i][2] * world[2] + state[3 + i]
            }
            let z = max(c[2], 0.1)
            return CGPoint(x: fit.centre.x + state[6] * c[0] / z, y: fit.centre.y + state[6] * c[1] / z)
        }
    }

    private func refined(_ state: [Double], _ fit: Fit) -> [CGPoint] {
        let m = floorMatrix(state, fit)
        return CourtGeometry.paintCorners(court).map { project(m, $0) }
    }

    // MARK: - Paint

    struct Image {
        let pixels: UnsafeMutablePointer<UInt8>
        let width, height, stride: Int

        func colour(_ x: Double, _ y: Double) -> (Double, Double, Double)? {
            let column = Int((x + 0.5).rounded(.down)), row = Int((y + 0.5).rounded(.down))
            guard column >= 0, column < width, row >= 0, row < height else { return nil }
            let p = pixels + row * stride + column * 4
            return (Double(p[0]), Double(p[1]), Double(p[2]))
        }
    }

    struct Match {
        let curve, sample: Int
        let pixel: CGPoint
        let nx, ny: Double
    }

    /// How much a point differs from the ground on both sides along the normal. Works for
    /// paint of any colour; a plain edge (kerb, shadow) scores low.
    func response(_ image: Image, _ x: Double, _ y: Double, _ nx: Double, _ ny: Double) -> Double {
        // Mean colour over a short run along the line, so speckled ground averages out.
        func strip(_ x: Double, _ y: Double) -> (Double, Double, Double)? {
            var sum = (0.0, 0.0, 0.0)
            for a in settings.along_px {
                guard let c = image.colour(x + a * ny, y - a * nx) else { return nil }
                sum = (sum.0 + c.0, sum.1 + c.1, sum.2 + c.2)
            }
            let n = Double(settings.along_px.count)
            return (sum.0 / n, sum.1 / n, sum.2 / n)
        }
        guard let centre = strip(x, y) else { return 0 }
        func difference(_ other: (Double, Double, Double)) -> Double {
            (abs(centre.0 - other.0) + abs(centre.1 - other.1) + abs(centre.2 - other.2)) / 3
        }
        var best = 0.0
        for w in settings.half_widths_px {
            guard let a = strip(x - w * nx, y - w * ny),
                  let b = strip(x + w * nx, y + w * ny) else { continue }
            best = max(best, min(difference(a), difference(b)))
        }
        return best
    }

    func matches(_ image: Image, _ matrix: [Double], _ curves: [[CGPoint]],
                 radius: Int, shift: Int = 0, contrast: Double? = nil) -> [Match] {
        let bar = contrast ?? settings.min_contrast
        var found: [Match] = []
        for (c, curve) in curves.enumerated() {
            let pixels = curve.map { project(matrix, $0) }
            for (i, p) in pixels.enumerated() {
                let a = pixels[max(i - 1, 0)], b = pixels[min(i + 1, pixels.count - 1)]
                let length = distance(a, b)
                if length < 1e-6 { continue }
                let nx = -(b.y - a.y) / length, ny = (b.x - a.x) / length
                var best: (score: Double, offset: Double)?
                for offset in -radius...radius {
                    let o = Double(offset)
                    let at = Double(offset + shift)
                    let value = response(image, p.x + at * nx, p.y + at * ny, nx, ny)
                    if value < bar { continue }
                    // Prefer paint close to where the model already is.
                    let score = value * (1 - 0.5 * abs(o) / Double(radius + 1))
                    if score > best?.score ?? -.infinity { best = (score, o) }
                }
                if let best {
                    found.append(Match(curve: c, sample: i,
                                       pixel: CGPoint(x: p.x + best.offset * nx, y: p.y + best.offset * ny),
                                       nx: nx, ny: ny))
                }
            }
        }
        return found
    }

    /// How much more of each curve lies on paint than the ground just beside it does.
    /// Comparing with parallel copies keeps rough ground from passing as paint.
    func support(_ image: Image, _ matrix: [Double], _ curves: [[CGPoint]],
                 contrast: Double? = nil) -> [Double] {
        func shares(_ shift: Int) -> [Double] {
            let found = matches(image, matrix, curves, radius: settings.on_line_px, shift: shift,
                                contrast: contrast)
            return curves.indices.map { curve in
                Double(found.filter { $0.curve == curve }.count) / Double(curves[curve].count)
            }
        }
        let on = shares(0), left = shares(-settings.beside_px), right = shares(settings.beside_px)
        return on.indices.map { on[$0] - (left[$0] + right[$0]) / 2 }
    }

    // MARK: - Solver

    func residuals(_ state: [Double], _ fit: Fit, _ found: [Match]) -> [Double] {
        let matrix = floorMatrix(state, fit)
        let painted = curves(depth: state[7], radius: state[8])
        let limit = settings.outlier_px * fit.widthScale
        var out = found.map { match in
            let p = project(matrix, painted[match.curve][match.sample])
            let r = match.nx * (p.x - match.pixel.x) + match.ny * (p.y - match.pixel.y)
            return r / (1 + (r / limit) * (r / limit)).squareRoot()  // far matches count less
        }
        let seen = lanePoints(depth: state[7]).map { project(matrix, $0) } + rimPoints(state, fit)
        for (i, (p, tap)) in zip(seen, fit.paint + fit.rim).enumerated() {
            let sigma = (i < 4 ? settings.tap_sigma_px : settings.rim_sigma_px) * fit.widthScale
            out.append((p.x - tap.x) / sigma)
            out.append((p.y - tap.y) / sigma)
        }
        // The main camera's focal length is roughly known.
        let nominal = settings.focal_fraction * 2 * fit.centre.x
        out.append((state[6] - nominal) / (0.08 * nominal))
        out.append((state[8] - 6) / settings.circle_sigma_ft)
        return out
    }

    /// Damped Gauss-Newton with the matches held fixed.
    func solve(_ start: [Double], _ fit: Fit, _ found: [Match], steps: Int,
               residuals custom: (([Double]) -> [Double])? = nil) -> [Double] {
        let cost = custom ?? { residuals($0, fit, found) }
        var state = start
        var damping = 1e-3
        let count = state.count
        for _ in 0..<steps {
            let r = cost(state)
            let jacobian = (0..<count).map { k in  // one column per parameter
                var moved = state
                let step = 1e-6 * max(abs(state[k]), 1)
                moved[k] += step
                return zip(cost(moved), r).map { ($0 - $1) / step }
            }
            var rows = (0..<count).map { i in
                (0..<count).map { j in zip(jacobian[i], jacobian[j]).reduce(0) { $0 + $1.0 * $1.1 } }
                    + [zip(jacobian[i], r).reduce(0) { $0 + $1.0 * $1.1 }]
            }
            for i in 0..<count { rows[i][i] += damping * (rows[i][i] + 1e-6) }
            guard let change = Self.eliminate(rows) else { break }
            let trial = zip(state, change).map { $0 - $1 }
            let after = cost(trial)
            if after.reduce(0, { $0 + $1 * $1 }) < r.reduce(0, { $0 + $1 * $1 }) {
                state = trial
                damping /= 4
            } else {
                damping *= 8
            }
        }
        return state
    }

    /// Gauss-Jordan on an augmented square system.
    private static func eliminate(_ input: [[Double]]) -> [Double]? {
        var rows = input
        let n = rows.count
        for column in 0..<n {
            let pivot = (column..<n).max { abs(rows[$0][column]) < abs(rows[$1][column]) }!
            guard abs(rows[pivot][column]) > 1e-12 else { return nil }
            rows.swapAt(column, pivot)
            for row in 0..<n where row != column {
                let factor = rows[row][column] / rows[column][column]
                for k in column...n { rows[row][k] -= factor * rows[column][k] }
            }
        }
        return (0..<n).map { rows[$0][n] / rows[$0][$0] }
    }

    /// Camera that best explains the six taps, tried from several starting places.
    private func fromTaps(_ fit: Fit) -> [Double] {
        var best: (cost: Double, state: [Double])?
        for away in [20.0, 30, 45] {
            for height in [2.0, 5] {
                let start = [0, 0, 0, 0, height - 0.1 * away, away,
                             settings.focal_fraction * 2 * fit.centre.x, -CourtGeometry.rimFromBaseline, 6]
                let state = solve(start, fit, [], steps: 40)
                let cost = residuals(state, fit, []).reduce(0) { $0 + $1 * $1 }
                if cost < best?.cost ?? .infinity { best = (cost, state) }
            }
        }
        return best!.state
    }

    func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
}
