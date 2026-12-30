import CoreGraphics

/// Whether six points can be a real court seen by a real camera, and what to draw for them.
extension Calibration {
    /// A rim is 10 ft up and 1.5 ft wide, so its floor point is about 6.7 rim widths below it
    /// wherever the phone stands. Jaden's own sessions gave 5.8 and 6.6.
    private static let rimHeightInWidths = 3.5...12.0

    /// What is wrong with the points, in words for the player. Nil when they could be a court.
    var problem: String? {
        guard isValid, let toImage = toCourt?.inverse else { return "Those points don't make a court." }
        let corners = paint.map { CGPoint(x: $0[0], y: $0[1]) }
        // From above the floor, the corners always run clockwise and never fold in.
        let turns = (0..<4).map { i in
            let a = corners[i], b = corners[(i + 1) % 4], c = corners[(i + 2) % 4]
            return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
        }
        guard turns.allSatisfy({ $0 > 0 }) else { return "The key's corners are crossed or out of order." }
        guard let under = toImage.inFront(.zero, like: CourtGeometry.paintCorners(courtType)[0]),
              Self.rimHeightInWidths.contains((under.y - rim.center.y) / rim.width) else {
            return "The rim and the key don't line up."
        }
        return nil
    }

    /// The painted lines in image pixels. A line stops where it passes behind the camera;
    /// projecting past that point would draw it upside down, in the sky.
    var outline: (three: [[CGPoint]], key: [[CGPoint]], circle: [[CGPoint]]) {
        guard let toImage = toCourt?.inverse else { return ([], [], []) }
        let corners = CourtGeometry.paintCorners(courtType)
        func visible(_ line: [CGPoint]) -> [[CGPoint]] {
            var runs: [[CGPoint]] = [[]]
            for point in line {
                if let p = toImage.inFront(point, like: corners[0]) {
                    runs[runs.count - 1].append(p)
                } else if !runs[runs.count - 1].isEmpty {
                    runs.append([])
                }
            }
            return runs.filter { $0.count > 1 }
        }
        return (visible(CourtGeometry.threePointLine(courtType)), visible(corners + [corners[0]]),
                visible(CourtGeometry.freeThrowArc()))
    }
}

extension Homography {
    /// Nil when `p` is on the other side of the camera from `seen`, a point known to be in view.
    func inFront(_ p: CGPoint, like seen: CGPoint) -> CGPoint? {
        func depth(_ q: CGPoint) -> Double { m[6] * Double(q.x) + m[7] * Double(q.y) + m[8] }
        let reference = depth(seen)
        guard reference != 0, depth(p) / reference > 0.01 else { return nil }
        return project(p)
    }
}

/// Which touches count as placing a calibration point.
enum TapFilter {
    /// Faster than anyone aims: a double tap or a second finger.
    static let shortestGap = 0.35
    /// Points on screen. The two rim edges are the closest real pair, about 20 apart.
    static let closest = 8.0

    static func accepts(_ point: CGPoint, placed: [CGPoint], sinceLast seconds: Double, picture: CGRect) -> Bool {
        picture.contains(point) && seconds >= shortestGap
            && placed.allSatisfy { hypot($0.x - point.x, $0.y - point.y) >= closest }
    }
}
