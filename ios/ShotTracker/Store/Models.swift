import Foundation
import SwiftData

@Model
final class SessionRecord {
    var id = UUID()
    var date = Date()
    var courtType: String
    var calibration: Data
    /// File name inside Documents; nil once the video is deleted.
    var videoFile: String?
    var status = "live"
    @Relationship(deleteRule: .cascade, inverse: \ShotRecord.session)
    var shots: [ShotRecord] = []

    init(courtType: CourtType, calibration: Data, videoFile: String?) {
        self.courtType = courtType.rawValue
        self.calibration = calibration
        self.videoFile = videoFile
    }
}

@Model
final class ShotRecord {
    var session: SessionRecord?
    var releaseTime: Double
    var courtX: Double?
    var courtY: Double?
    var zone: String
    var result: String
    var confidence: Double
    var nearLine: Bool
    var editedByUser = false
    /// Body form, read from the video after the session. `gap` says how far two readings of the
    /// same shot differ. `formHand` is the hand it was read for; nil until it has been read.
    var formHand: String?
    var kneeBend: Double?
    var kneeGap: Double?
    var elbowBend: Double?
    var elbowGap: Double?

    init(_ shot: ShotEvent) {
        releaseTime = shot.releaseTime
        courtX = shot.courtPoint.map { Double($0.x) }
        courtY = shot.courtPoint.map { Double($0.y) }
        zone = shot.zone.rawValue
        result = shot.result.rawValue
        confidence = shot.confidence
        nearLine = shot.nearLine
    }
}
