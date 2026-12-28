import CoreVideo
import Foundation

/// Finds the court with no taps: a coarse search over where the phone is and where it
/// points, scored against a map of thin painted lines, then the best guesses refined
/// with the snapper's own solver.
/// Port of prototype/shotvision/autofit.py. Change Python first.
extension LineSnapper {
    struct Found {
        /// Where the lane lines are painted to, then the free-throw corners, in tap order.
        let paint: [CGPoint]
        /// Regulation corners, which zones are measured from.
        let court: [CGPoint]
        /// Placed by assuming the rim height, so worth checking.
        let rim: [CGPoint]
    }

    /// Nil if no fit is good enough. Takes a few seconds, so call it off the main thread.
    func find(_ buffer: CVPixelBuffer) -> Found? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let image = Image(pixels: base.assumingMemoryBound(to: UInt8.self),
                          width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                          stride: CVPixelBufferGetBytesPerRow(buffer))
        let fit = Fit(centre: CGPoint(x: Double(image.width) / 2, y: Double(image.height) / 2),
                      paint: [], rim: [], widthScale: Double(image.width) / 1920)
        let focal = settings.focal_fraction * Double(image.width)

        var best: (score: Double, weakest: Double, state: [Double])?
        for guess in search(lineMap(image), fit, focal).prefix(settings.refine_count) {
            if Task.isCancelled { return nil }
            let state = refine(image, guess, fit, lane: settings.assumed_lane_ft)
            guard plausible(state, fit) else { continue }
            let shares = confidence(image, state, fit)
            let (score, weakest) = rank(shares)
            guard min(shares[2], shares[3]) >= settings.min_support,
                  score >= settings.min_find_support else { continue }
            if best == nil || score + weakest > best!.score + best!.weakest {
                best = (score, weakest, state)
            }
            if weakest >= settings.sure_find_support { break }
        }
        guard var found = best else { return nil }

        // Fit once more with the lane lines drawn as long as they really are.
        let length = laneEnd(image, found.state, fit)
        var start = found.state
        start[7] = freeThrowY - length
        let polished = refine(image, start, fit, lane: length)
        if plausible(polished, fit) {
            let again = rank(confidence(image, polished, fit))
            if again.0 + again.1 >= found.score + found.weakest { found.state = polished }
        }
        var state = found.state
        state[7] = freeThrowY - laneEnd(image, state, fit)
        let matrix = floorMatrix(state, fit)
        return Found(paint: lanePoints(depth: state[7]).map { project(matrix, $0) },
                     court: CourtGeometry.paintCorners(court).map { project(matrix, $0) },
                     rim: rimPoints(state, fit))
    }

    // MARK: - Line map

    private static let scale = 4  // the search runs on a quarter-size line map

    private struct LineMap {
        let width, height: Int
        let values: [Float]
    }

    /// Short line-shaped averaging kernels, as (dx, dy) offsets, with their angle in degrees.
    private static let kernels: [(degrees: Double, offsets: [(Int, Int)])] = [
        (0, (-6...6).map { ($0, 0) }),
        (8, [(-6, -1), (-5, -1), (-4, -1), (-3, -1), (-2, 0), (-1, 0), (0, 0), (1, 0), (2, 0), (3, 0), (4, 1), (5, 1), (6, 1)]),
        (-8, [(4, -1), (5, -1), (6, -1), (-2, 0), (-1, 0), (0, 0), (1, 0), (2, 0), (3, 0), (-6, 1), (-5, 1), (-4, 1), (-3, 1)]),
        (20, [(-6, -2), (-5, -2), (-4, -1), (-3, -1), (-2, -1), (-1, 0), (0, 0), (1, 0), (2, 1), (3, 1), (4, 1), (5, 2), (6, 2)]),
        (-20, [(5, -2), (6, -2), (2, -1), (3, -1), (4, -1), (-1, 0), (0, 0), (1, 0), (-4, 1), (-3, 1), (-2, 1), (-6, 2), (-5, 2)]),
        (35, [(-5, -3), (-4, -2), (-3, -2), (-2, -1), (-1, -1), (0, 0), (1, 1), (2, 1), (3, 2), (4, 2), (5, 3)]),
        (-35, [(5, -3), (3, -2), (4, -2), (1, -1), (2, -1), (0, 0), (-2, 1), (-1, 1), (-4, 2), (-3, 2), (-5, 3)]),
        (55, [(-3, -5), (-2, -4), (-2, -3), (-1, -2), (-1, -1), (0, 0), (1, 1), (1, 2), (2, 3), (2, 4), (3, 5)]),
        (-55, [(3, -5), (2, -4), (2, -3), (1, -2), (1, -1), (0, 0), (-1, 1), (-1, 2), (-2, 3), (-2, 4), (-3, 5)]),
        (90, (-6...6).map { (0, $0) })]

    /// Quarter-size map, 1 on a line and fading with distance from it.
    private func lineMap(_ image: Image) -> LineMap {
        let width = image.width / 2, height = image.height / 2
        var half = [Float](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            for x in 0..<width {
                let p = image.pixels + 2 * y * image.stride + 8 * x, q = p + image.stride
                for c in 0..<3 {
                    half[(y * width + x) * 3 + c] = Float((Int(p[c]) + Int(p[c + 4]) + Int(q[c]) + Int(q[c + 4]) + 2) / 4)
                }
            }
        }
        // Mirrors an index back inside the picture.
        func inside(_ i: Int, _ n: Int) -> Int { i < 0 ? min(-i, n - 1) : i >= n ? max(2 * n - 2 - i, 0) : i }
        let contrast = Float(settings.min_contrast) * 3
        var masks = [[Bool]](repeating: [], count: Self.kernels.count)
        masks.withUnsafeMutableBufferPointer { masks in
            half.withUnsafeBufferPointer { half in
                DispatchQueue.concurrentPerform(iterations: Self.kernels.count) { k in
                    let kernel = Self.kernels[k]
                    var smooth = [Float](repeating: 0, count: half.count)
                    smooth.withUnsafeMutableBufferPointer { smooth in
                        for (dx, dy) in kernel.offsets {
                            for y in 0..<height {
                                let row = inside(y + dy, height) * width
                                for x in 0..<width {
                                    let from = (row + inside(x + dx, width)) * 3, to = (y * width + x) * 3
                                    smooth[to] += half[from]
                                    smooth[to + 1] += half[from + 1]
                                    smooth[to + 2] += half[from + 2]
                                }
                            }
                        }
                        let count = Float(kernel.offsets.count)
                        for i in smooth.indices { smooth[i] /= count }
                    }
                    var ridge = [Bool](repeating: false, count: width * height)
                    let radians = kernel.degrees * .pi / 180
                    for w in [2.0, 4.0] {
                        // Step across the line, both ways.
                        let sx = Int((-w * sin(radians)).rounded(.toNearestOrEven))
                        let sy = Int((w * cos(radians)).rounded(.toNearestOrEven))
                        for y in 0..<height {
                            let ya = (y - sy + height) % height, yb = (y + sy + height) % height
                            for x in 0..<width {
                                let xa = (x - sx + width) % width, xb = (x + sx + width) % width
                                let centre = (y * width + x) * 3
                                let a = (ya * width + xa) * 3, b = (yb * width + xb) * 3
                                var first: Float = 0, second: Float = 0
                                for c in 0..<3 {
                                    first += abs(smooth[centre + c] - smooth[a + c])
                                    second += abs(smooth[centre + c] - smooth[b + c])
                                }
                                if min(first, second) >= contrast { ridge[y * width + x] = true }
                            }
                        }
                    }
                    masks[k] = ridge
                }
            }
        }
        var ridge = masks[0]
        for mask in masks.dropFirst() {
            for i in ridge.indices where mask[i] { ridge[i] = true }
        }
        dropSpecks(&ridge, width: width, height: height, smallest: 40)

        let small = (width: image.width / Self.scale, height: image.height / Self.scale)
        var far = [Float](repeating: 1e9, count: small.width * small.height)
        for y in 0..<small.height {
            for x in 0..<small.width {
                let i = 2 * y * width + 2 * x
                if ridge[i] || ridge[i + 1] || ridge[i + width] || ridge[i + width + 1] { far[y * small.width + x] = 0 }
            }
        }
        // Two-pass chamfer distance to the nearest line pixel.
        let straight: Float = 0.955, diagonal: Float = 1.3693
        for (ys, xs, step) in [(Array(0..<small.height), Array(0..<small.width), -1),
                               (Array((0..<small.height).reversed()), Array((0..<small.width).reversed()), 1)] {
            for y in ys {
                for x in xs {
                    let i = y * small.width + x
                    var value = far[i]
                    if x + step >= 0, x + step < small.width { value = min(value, far[i + step] + straight) }
                    if y + step >= 0, y + step < small.height {
                        let row = i + step * small.width
                        value = min(value, far[row] + straight)
                        if x > 0 { value = min(value, far[row - 1] + diagonal) }
                        if x + 1 < small.width { value = min(value, far[row + 1] + diagonal) }
                    }
                    far[i] = value
                }
            }
        }
        return LineMap(width: small.width, height: small.height,
                       values: far.map { exp(-0.5 * ($0 / 1.5) * ($0 / 1.5)) })
    }

    /// Clears connected groups too small to be part of a line.
    private func dropSpecks(_ mask: inout [Bool], width: Int, height: Int, smallest: Int) {
        var seen = [Bool](repeating: false, count: mask.count)
        var group: [Int] = []
        for first in mask.indices where mask[first] && !seen[first] {
            group = [first]
            seen[first] = true
            var next = 0
            while next < group.count {
                let x = group[next] % width, y = group[next] / width
                next += 1
                for ny in max(y - 1, 0)...min(y + 1, height - 1) {
                    for nx in max(x - 1, 0)...min(x + 1, width - 1) where mask[ny * width + nx] && !seen[ny * width + nx] {
                        seen[ny * width + nx] = true
                        group.append(ny * width + nx)
                    }
                }
            }
            if group.count < smallest {
                for i in group { mask[i] = false }
            }
        }
    }

    // MARK: - Search

    /// The best camera for every position, over all small changes of aim, best first.
    private func search(_ lines: LineMap, _ fit: Fit, _ focal: Double) -> [[Double]] {
        let depth = freeThrowY - settings.assumed_lane_ft
        // Between the rule book and the roomier circles found on real courts.
        let painted = curves(depth: depth, radius: 6.25)
        let points = painted.flatMap { $0 }
        let step = 2
        let shiftX = Array(stride(from: -(lines.width / 2), through: lines.width / 2, by: step))
        let shiftY = Array(stride(from: -(lines.height / 3), through: lines.height / 3, by: step))
        let pad = max(shiftX.last!, shiftY.last!) + 2
        let wide = lines.width + 2 * pad, tall = lines.height + 2 * pad
        let beside = max(Int((Double(settings.beside_px) / Double(Self.scale)).rounded(.toNearestOrEven)), 2)

        // How much more line each spot has than the spots just above and below it.
        var padded = [Float](repeating: 0, count: wide * tall)
        for y in 0..<lines.height {
            for x in 0..<lines.width { padded[(y + pad) * wide + x + pad] = lines.values[y * lines.width + x] }
        }
        var gain = padded
        for y in 0..<tall {
            for x in 0..<wide {
                let above = y >= beside ? padded[(y - beside) * wide + x] : 0
                let below = y + beside < tall ? padded[(y + beside) * wide + x] : 0
                gain[y * wide + x] -= (above + below) / 2
            }
        }

        let positions = settings.search_x_ft.flatMap { side in
            settings.search_distance_ft.flatMap { away in
                settings.search_height_ft.map { (side, away, $0) }
            }
        }
        var results = [(score: Float, state: [Double])?](repeating: nil, count: positions.count)
        results.withUnsafeMutableBufferPointer { results in
            gain.withUnsafeBufferPointer { gain in
                DispatchQueue.concurrentPerform(iterations: positions.count) { p in
                    let (side, away, height) = positions[p]
                    let state = lookAt(x: side, y: away, height: height, focal: focal, depth: depth)
                    let m = floorMatrix(state, fit)
                    if sag(m) < settings.min_circle_depth_px * Double(fit.centre.x) / 960 { return }
                    let ws = points.map { m[6] * $0.x + m[7] * $0.y + m[8] }
                    let sign: Double = ws.reduce(0, +) < 0 ? -1 : 1
                    if ws.contains(where: { $0 * sign <= 0 }) { return }  // partly behind the camera
                    var xy = points.map { point -> (x: Int, y: Int) in
                        let q = project(m, point)
                        return (Int((q.x / Double(Self.scale)).rounded(.down)),
                                Int((q.y / Double(Self.scale)).rounded(.down)))
                    }
                    let xs = xy.map(\.x), ys = xy.map(\.y)
                    if xs.max()! - xs.min()! > lines.width || ys.max()! - ys.min()! < 4 { return }
                    // Keep points inside the padded map for every shift.
                    for i in xy.indices {
                        xy[i].x = min(max(xy[i].x, -pad + shiftX.last!), lines.width + pad - 1 - shiftX.last!)
                        xy[i].y = min(max(xy[i].y, -pad + shiftY.last! + 2), lines.height + pad - 3 - shiftY.last!)
                    }
                    let count = shiftX.count * shiftY.count
                    var total = [Float](repeating: 0, count: count)
                    var weakest = [Float](repeating: .infinity, count: count)
                    var one = [Float](repeating: 0, count: count)
                    var start = 0
                    for curve in painted {
                        for i in one.indices { one[i] = 0 }
                        one.withUnsafeMutableBufferPointer { one in
                            for point in xy[start..<start + curve.count] {
                                let at = (point.y + pad) * wide + point.x + pad
                                for (row, dy) in shiftY.enumerated() {
                                    var index = at + dy * wide + shiftX[0]
                                    for column in 0..<shiftX.count {
                                        one[row * shiftX.count + column] += gain[index]
                                        index += step
                                    }
                                }
                            }
                        }
                        let n = Float(curve.count)
                        for i in 0..<count {
                            total[i] += one[i] / n
                            weakest[i] = min(weakest[i], one[i] / n)
                        }
                        start += curve.count
                    }
                    var best = 0
                    var score = -Float.infinity
                    for i in 0..<count {
                        // Every curve has to show, so the weakest one counts again.
                        let value = total[i] / Float(painted.count) + weakest[i]
                        if value > score { (best, score) = (i, value) }
                    }
                    let aimed = aimed(state, dx: Double(shiftX[best % shiftX.count] * Self.scale),
                                      dy: Double(shiftY[best / shiftX.count] * Self.scale), focal: focal)
                    results[p] = (score, aimed)
                }
            }
        }
        return results.compactMap { $0 }.sorted { $0.score > $1.score }.map(\.state)
    }

    /// The rotation vector of a rotation matrix.
    private func vector(_ r: [[Double]]) -> [Double] {
        let angle = acos(max(-1, min(1, (r[0][0] + r[1][1] + r[2][2] - 1) / 2)))
        if angle < 1e-9 { return [0, 0, 0] }
        let k = angle / (2 * sin(angle))
        return [k * (r[2][1] - r[1][2]), k * (r[0][2] - r[2][0]), k * (r[1][0] - r[0][1])]
    }

    /// Camera state for a level phone at (x, y, height) facing the free-throw line.
    private func lookAt(x: Double, y: Double, height: Double, focal: Double, depth: Double) -> [Double] {
        let eye = [x, y, -height]  // world z points down
        func unit(_ v: [Double]) -> [Double] {
            let length = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
            return v.map { $0 / length }
        }
        let forward = unit([-x, freeThrowY - y, height])
        let right = unit([-forward[1], forward[0], 0])
        let down = [forward[1] * right[2] - forward[2] * right[1],
                    forward[2] * right[0] - forward[0] * right[2],
                    forward[0] * right[1] - forward[1] * right[0]]
        let r = [right, down, forward]
        let turn = vector(r.map { [$0[0], $0[2], -$0[1]] })  // undo the facing-the-basket rotation
        let t = r.map { row in -(row[0] * eye[0] + row[1] * eye[1] + row[2] * eye[2]) }
        return turn + t + [focal, depth, 6.25]
    }

    /// The same camera turned so the picture moves by (dx, dy) pixels.
    private func aimed(_ state: [Double], dx: Double, dy: Double, focal: Double) -> [Double] {
        func times(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
            (0..<3).map { i in (0..<3).map { j in (0..<3).reduce(0) { $0 + a[i][$1] * b[$1][j] } } }
        }
        let turn = times(rodrigues([0, atan(dx / focal), 0]), rodrigues([-atan(dy / focal), 0, 0]))
        var moved = state
        moved.replaceSubrange(0..<3, with: vector(times(turn, rodrigues(state))))
        for i in 0..<3 {
            moved[3 + i] = turn[i][0] * state[3] + turn[i][1] * state[4] + turn[i][2] * state[5]
        }
        return moved
    }

    // MARK: - Judging a fit

    /// Camera height in feet and roll in radians.
    private func pose(_ state: [Double]) -> (height: Double, roll: Double) {
        let r = rotation(state)
        let down = -(r[0][2] * state[3] + r[1][2] * state[4] + r[2][2] * state[5])
        return (-down, asin(max(-1, min(1, r[0][2]))))
    }

    /// The snapper's line residuals, with loose limits standing in for the taps.
    private func refine(_ image: Image, _ start: [Double], _ fit: Fit, lane: Double) -> [Double] {
        var state = start
        let nominal = settings.focal_fraction * 2 * fit.centre.x
        let low = settings.search_height_ft.first!, high = settings.search_height_ft.last!
        for radius in settings.search_radius_px {
            let found = matches(image, floorMatrix(state, fit), curves(depth: state[7], radius: state[8]),
                                radius: max(Int(Double(radius) * fit.widthScale), 2))
            if found.count < settings.samples_per_curve { break }
            state = solve(state, fit, found, steps: settings.solver_steps) { s in
                let (height, roll) = pose(s)
                // Without taps, height, distance and zoom can trade off, so hold the lens firmly.
                return residuals(s, fit, found) + [
                    (s[6] - nominal) / (0.03 * nominal),
                    roll / (4 * .pi / 180),
                    max(low - height, 0, height - high) / 0.05,
                    (s[7] - (freeThrowY - lane)) / 3]
            }
        }
        return state
    }

    /// How many pixels the free-throw circle bulges away from the free-throw line.
    private func sag(_ matrix: [Double]) -> Double {
        let a = project(matrix, CGPoint(x: -half, y: freeThrowY))
        let b = project(matrix, CGPoint(x: half, y: freeThrowY))
        let top = project(matrix, CGPoint(x: 0, y: freeThrowY + 6))
        let size = distance(a, b)
        if size < 1e-6 { return 0 }
        return abs((b.x - a.x) * (top.y - a.y) - (b.y - a.y) * (top.x - a.x)) / size
    }

    /// A real phone standing on the court, seeing a key that is not squashed flat.
    private func plausible(_ state: [Double], _ fit: Fit) -> Bool {
        let (height, roll) = pose(state)
        guard height >= settings.search_height_ft.first! - 0.3,
              height <= settings.search_height_ft.last! + 0.5,
              abs(roll) <= 10 * .pi / 180 else { return false }
        let nominal = settings.focal_fraction * 2 * fit.centre.x
        let matrix = floorMatrix(state, fit)
        guard abs(state[6] / nominal - 1) <= 0.15,
              sag(matrix) >= settings.min_circle_depth_px * Double(fit.centre.x) / 960 else { return false }
        return [-half, half].allSatisfy { x in
            let p = project(matrix, CGPoint(x: x, y: freeThrowY))
            return p.x >= 0 && p.x < 2 * fit.centre.x && p.y >= 0 && p.y < 2 * fit.centre.y
        }
    }

    /// `support` for each curve, with the contrast bar raised above this ground's grain.
    /// Without taps nothing else vouches for a fit, and sunlit asphalt passes the ordinary bar.
    private func confidence(_ image: Image, _ state: [Double], _ fit: Fit) -> [Double] {
        let painted = curves(depth: state[7], radius: state[8])
        let matrix = floorMatrix(state, fit)
        var grain: [Double] = []
        for curve in painted {
            let pixels = curve.map { project(matrix, $0) }
            for (i, p) in pixels.enumerated() {
                let a = pixels[max(i - 1, 0)], b = pixels[min(i + 1, pixels.count - 1)]
                let size = distance(a, b)
                if size < 1e-6 { continue }
                let nx = -(b.y - a.y) / size, ny = (b.x - a.x) / size
                for side in [-settings.beside_px, settings.beside_px] {
                    // The strongest of the same few offsets `support` is allowed to try.
                    grain.append((side - settings.on_line_px...side + settings.on_line_px).map {
                        response(image, p.x + Double($0) * nx, p.y + Double($0) * ny, nx, ny)
                    }.max()!)
                }
            }
        }
        grain.sort()
        let at = settings.grain_percentile / 100 * Double(max(grain.count - 1, 0))
        var bar = settings.min_contrast
        if !grain.isEmpty {
            let low = grain[Int(at)], high = grain[min(Int(at) + 1, grain.count - 1)]
            bar = max(bar, low + (high - low) * (at - at.rounded(.down)))
        }
        return support(image, matrix, painted, contrast: bar)
    }

    /// Average support and the weakest line. A fit that misses one line shows in the second.
    private func rank(_ shares: [Double]) -> (Double, Double) {
        (shares.reduce(0, +) / Double(shares.count), shares.min()!)
    }

    /// How far the lane lines run from the free-throw line before the paint stops.
    private func laneEnd(_ image: Image, _ state: [Double], _ fit: Fit) -> Double {
        let matrix = floorMatrix(state, fit)
        let furthest = CourtGeometry.freeThrowFromBaseline  // a regulation baseline
        var end = 0.0, length = 0.0
        var gap = 0
        while length + 0.5 <= furthest && gap < 4 {
            length += 0.5
            var seen = false
            for x in [-half, half] {
                let a = project(matrix, CGPoint(x: x, y: freeThrowY - length + 0.25))
                let b = project(matrix, CGPoint(x: x, y: freeThrowY - length - 0.25))
                let size = distance(a, b)
                if size < 1e-6 { continue }
                let nx = -(b.y - a.y) / size, ny = (b.x - a.x) / size
                if (-3...3).contains(where: {
                    response(image, a.x + Double($0) * nx, a.y + Double($0) * ny, nx, ny) >= settings.min_contrast
                }) { seen = true }
            }
            if seen {
                end = length
                gap = 0
            } else {
                gap += 1
            }
        }
        return min(max(end, 6), furthest)
    }
}
