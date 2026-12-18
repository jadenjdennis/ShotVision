import CoreGraphics
import Foundation

/// Court frame, in feet: origin on the floor under the rim centre, x to the right and
/// y toward half court, as seen from half court facing the basket.
/// Mirrors prototype/shotvision/court.py.
enum CourtType: String, CaseIterable, Codable, Identifiable {
    case highSchool = "high_school"
    case college
    case nba

    var id: String { rawValue }
    var title: String {
        switch self {
        case .highSchool: "High school"
        case .college: "College"
        case .nba: "NBA"
        }
    }
    var paintWidth: Double { self == .nba ? 16 : 12 }
    var arcRadius: Double {
        switch self {
        case .highSchool: 19.75
        case .college: 22 + 1.75 / 12
        case .nba: 23.75
        }
    }
    /// Distance of the straight corner lines; equals the radius when there are none.
    var cornerX: Double {
        switch self {
        case .highSchool: 19.75
        case .college: 21 + 7.875 / 12
        case .nba: 22
        }
    }
}

enum Zone: String, CaseIterable, Codable {
    case layup, midrange, three = "3pt", unknown
    var title: String {
        switch self {
        case .layup: "Layup"
        case .midrange: "Midrange"
        case .three: "3PT"
        case .unknown: "Unknown"
        }
    }
}

enum CourtGeometry {
    static let rimFromBaseline = 5.25
    static let freeThrowFromBaseline = 19.0
    static let paintCornerNames = ["Left side line of the key: far end", "Right side line of the key: far end",
                                   "Free-throw line: right end", "Free-throw line: left end"]

    static func paintCorners(_ court: CourtType) -> [CGPoint] {
        let half = court.paintWidth / 2
        let near = -rimFromBaseline
        let far = freeThrowFromBaseline - rimFromBaseline
        return [CGPoint(x: -half, y: near), CGPoint(x: half, y: near),
                CGPoint(x: half, y: far), CGPoint(x: -half, y: far)]
    }

    private static func breakY(_ court: CourtType) -> Double {
        max(court.arcRadius * court.arcRadius - court.cornerX * court.cornerX, 0).squareRoot()
    }

    static func isThree(_ court: CourtType, _ p: CGPoint) -> Bool {
        p.y <= breakY(court) ? abs(p.x) > court.cornerX : hypot(p.x, p.y) > court.arcRadius
    }

    static func distanceToThreeLine(_ court: CourtType, _ p: CGPoint) -> Double {
        p.y <= breakY(court) ? abs(abs(p.x) - court.cornerX) : abs(hypot(p.x, p.y) - court.arcRadius)
    }

    static func zone(_ court: CourtType, _ p: CGPoint, layupRadius: Double) -> Zone {
        if hypot(p.x, p.y) <= layupRadius { return .layup }
        return isThree(court, p) ? .three : .midrange
    }

    /// The half of the free-throw circle outside the key, to check the fit against paint.
    static func freeThrowArc() -> [CGPoint] {
        stride(from: 0.0, through: 180.0, by: 3).map { degrees in
            let a = degrees * .pi / 180
            return CGPoint(x: 6 * cos(a), y: freeThrowFromBaseline - rimFromBaseline + 6 * sin(a))
        }
    }

    static func threePointLine(_ court: CourtType) -> [CGPoint] {
        let arc = stride(from: -90.0, through: 90.0, by: 2).map { degrees in
            let a = degrees * .pi / 180
            return CGPoint(x: min(max(court.arcRadius * sin(a), -court.cornerX), court.cornerX),
                           y: court.arcRadius * cos(a))
        }
        // The straight sides run down to the baseline.
        return [CGPoint(x: -court.cornerX, y: -rimFromBaseline)] + arc
            + [CGPoint(x: court.cornerX, y: -rimFromBaseline)]
    }
}

/// Plane-to-plane mapping from four point pairs.
struct Homography {
    let m: [Double]  // row-major 3x3

    init?(from source: [CGPoint], to target: [CGPoint]) {
        guard source.count == 4, target.count == 4 else { return nil }
        var rows: [[Double]] = []
        for (s, t) in zip(source, target) {
            let (x, y, u, v) = (Double(s.x), Double(s.y), Double(t.x), Double(t.y))
            rows.append([x, y, 1, 0, 0, 0, -u * x, -u * y, u])
            rows.append([0, 0, 0, x, y, 1, -v * x, -v * y, v])
        }
        for column in 0..<8 {  // Gauss-Jordan with partial pivoting
            let pivot = (column..<8).max { abs(rows[$0][column]) < abs(rows[$1][column]) }!
            guard abs(rows[pivot][column]) > 1e-9 else { return nil }
            rows.swapAt(column, pivot)
            for row in 0..<8 where row != column {
                let factor = rows[row][column] / rows[column][column]
                for k in column..<9 { rows[row][k] -= factor * rows[column][k] }
            }
        }
        m = (0..<8).map { rows[$0][8] / rows[$0][$0] } + [1]
    }

    private init(matrix: [Double]) { m = matrix }

    var inverse: Homography? {
        let (a, b, c, d, e, f, g, h, i) = (m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8])
        let det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
        guard abs(det) > 1e-12 else { return nil }
        return Homography(matrix: [e * i - f * h, c * h - b * i, b * f - c * e,
                                   f * g - d * i, a * i - c * g, c * d - a * f,
                                   d * h - e * g, b * g - a * h, a * e - b * d].map { $0 / det })
    }

    func project(_ p: CGPoint) -> CGPoint? {
        let (x, y) = (Double(p.x), Double(p.y))
        let w = m[6] * x + m[7] * y + m[8]
        guard abs(w) > 1e-9 else { return nil }
        return CGPoint(x: (m[0] * x + m[1] * y + m[2]) / w, y: (m[3] * x + m[4] * y + m[5]) / w)
    }
}
