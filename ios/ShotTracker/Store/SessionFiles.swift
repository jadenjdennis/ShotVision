import Foundation

/// Per-session files in Documents: video, calibration JSON and shot CSV. The last two
/// use the prototype's formats so a filmed session can be scored with evaluate.py.
enum SessionFiles {
    static var folder: URL { URL.documentsDirectory }

    static func newVideoName(date: Date = .now) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "session_\(format.string(from: date)).mov"
    }

    static func csv(_ shots: [ShotEvent]) -> String {
        let rows = shots.map { shot in
            let x = shot.courtPoint.map { String(format: "%.2f", $0.x) } ?? ""
            let y = shot.courtPoint.map { String(format: "%.2f", $0.y) } ?? ""
            return String(format: "%.3f", shot.releaseTime)
                + ",\(shot.zone.rawValue),\(shot.result.rawValue),\(shot.confidence),\(x),\(y),\(shot.nearLine ? 1 : 0)"
        }
        return (["time,zone,result,confidence,court_x,court_y,near_line"] + rows).joined(separator: "\n") + "\n"
    }

    static func writeSidecars(videoName: String, calibration: Data, shots: [ShotEvent]) throws {
        let base = folder.appending(path: videoName).deletingPathExtension()
        try calibration.write(to: base.appendingPathExtension("calibration.json"))
        try Data(csv(shots).utf8).write(to: base.appendingPathExtension("shots.csv"))
    }

    /// Footage stays on the phone, so keep it out of iCloud backups.
    static func excludeFromBackup(_ name: String) {
        var url = folder.appending(path: name)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    static func delete(videoName: String, sidecarsToo: Bool) {
        let video = folder.appending(path: videoName)
        try? FileManager.default.removeItem(at: video)
        if sidecarsToo {
            let base = video.deletingPathExtension()
            for suffix in ["calibration.json", "shots.csv"] {
                try? FileManager.default.removeItem(at: base.appendingPathExtension(suffix))
            }
        }
    }
}
